-- A playing card, used both as plain data (rank, suit, ordering; also on the server) and as a sprite on the
-- client (position, texture, idle wobble, movement). Global constructor-style class: `require 'card'`
-- defines Card(rank, suit, x, y, texture, scaleX, scaleY).
-- Ranks: "A", "2".."10", "J", "Q", "K". Suits: "heart", "diamond", "club", "spade".
-- Methods take `self` explicitly, so a shallow table copy of a card is an independent card (messages.lua).

local love = require "love"
local horror_config = require "client/horror/config"
local horror = require "client/horror"

-- Idle wobble of cards: maximum sway angle (radians), speed factor of the sway and bob height in pixels.
local WOBBLE_ANGLE = math.rad(2)
local WOBBLE_SPEED = 0.5
local WOBBLE_BOB = 2

-- Zoom: the factor (1 = normal size) by which a card under the cursor is enlarged (HOVER_ZOOM) and by which
-- a card being dragged is (DRAG_ZOOM, bigger: it is held above the table), and how fast it grows or shrinks
-- (change of that factor per second).
local HOVER_ZOOM = 1.06
local DRAG_ZOOM = 1.12
local ZOOM_SPEED = 2.7

-- Tilt of a dragged card: it leans towards the side it is pulled to. The angle grows with the horizontal
-- speed (pixels per second of a window of the reference size, where a card is TILT_REFERENCE_HEIGHT pixels
-- high; in other windows the speed is measured in card heights, so the tilt looks the same) and reaches
-- TILT_MAX (radians) at TILT_FULL_SPEED and stays there; the card follows that angle with TILT_SMOOTHING
-- (1/s: the share of the way to the goal covered per second, about).
local TILT_MAX = math.rad(35)
local TILT_FULL_SPEED = 1000
local TILT_REFERENCE_HEIGHT = 260
local TILT_SMOOTHING = 14


-- Creates a card. x, y is its top-left corner on screen; texture is nil for data-only cards.
-- is_active: false while the card is flying (see move_to), true once it rests and may be clicked.
-- wobble_seed gives every card its own phase so the cards do not sway in sync.
function Card(rank, suit, x, y, texture, scaleX, scaleY)
    local self = {}
    self.rank = rank
    self.suit = suit
    self.x = x
    self.y = y
    self.texture = texture
    self.scaleX = scaleX
    self.scaleY = scaleY
    self.is_active = true
    -- zoom: extra draw scale around the card centre, see animate_zoom. tilt: extra rotation (radians) of a
    -- dragged card, see animate_tilt; tilt_last_x: its x in the previous frame while it is dragged.
    self.zoom = 1
    self.tilt = 0
    self.tilt_last_x = nil
    -- is_returning: the card was dragged and is still on its way back to its place in the hand, see
    -- move_in_hand.
    self.is_returning = false
    -- lift: how many pixels the card is raised above its place in the hand (set by the hand, used for its
    -- shadow, see client/shadows.lua).
    self.lift = 0
    self.wobble_seed = love.math.random() * 2 * math.pi
    -- look_left_texture: the same face with the pupils to the left (J, Q, K only, set by get_card).
    -- gaze_left / gaze_target / gaze_since: which of the two pictures is shown, which one the cursor asks
    -- for, and since when (see get_texture).
    self.look_left_texture = nil
    self.gaze_left = false
    self.gaze_target = false
    self.gaze_since = 0

    -- Returns the picture to draw. Jacks, queens and kings look at the cursor: when it is on the left of the
    -- card their pupils move to the left, otherwise they look right; the change comes
    -- horror_config.face_gaze_delay seconds late, as if they noticed it only a moment later.
    function self:get_texture()
        if self.look_left_texture == nil or not horror.is_on("face_gaze_enabled") then
            return self.texture
        end

        local mouse_x = love.mouse.getPosition()
        local wants_left = mouse_x < self.x + self.texture:getWidth() * self.scaleX / 2
        local now = love.timer.getTime()

        if wants_left ~= self.gaze_target then
            self.gaze_target = wants_left
            self.gaze_since = now
        end

        if self.gaze_target ~= self.gaze_left and now - self.gaze_since >= horror_config.face_gaze_delay then
            self.gaze_left = self.gaze_target
        end

        return self.gaze_left and self.look_left_texture or self.texture
    end

    -- Lets the zoom follow its goal for a frame of length dt: DRAG_ZOOM when `is_dragged`, else HOVER_ZOOM
    -- when `is_hovered`, else 1. The zoom changes at ZOOM_SPEED per second and stops exactly on the goal.
    -- Only drawing is affected, the card keeps its position and its hit area.
    function self:animate_zoom(dt, is_hovered, is_dragged)
        local goal = 1
        if is_dragged then
            goal = DRAG_ZOOM
        elseif is_hovered then
            goal = HOVER_ZOOM
        end
        local step = ZOOM_SPEED * dt

        if math.abs(goal - self.zoom) <= step then
            self.zoom = goal
        elseif goal > self.zoom then
            self.zoom = self.zoom + step
        else
            self.zoom = self.zoom - step
        end
    end

    -- Lets the tilt follow the horizontal speed of a card for a frame of length dt. While `is_dragged` the
    -- goal is the speed (this frame's change of x over dt) in units of TILT_FULL_SPEED, limited to -1..1,
    -- times TILT_MAX: a card pulled to the right leans right (clockwise). Otherwise the goal is 0, so the
    -- card straightens up. The tilt eases towards the goal and is exactly 0 when it has settled, so a card
    -- at rest takes the plain drawing path.
    function self:animate_tilt(dt, is_dragged)
        local goal = 0

        if is_dragged and self.tilt_last_x ~= nil and dt > 0 then
            local speed = (self.x - self.tilt_last_x) / dt * TILT_REFERENCE_HEIGHT / self:get_height()
            goal = math.max(-1, math.min(1, speed / TILT_FULL_SPEED)) * TILT_MAX
        end

        self.tilt_last_x = is_dragged and self.x or nil
        self.tilt = self.tilt + (goal - self.tilt) * math.min(1, TILT_SMOOTHING * dt)

        if goal == 0 and math.abs(self.tilt) < 1e-3 then
            self.tilt = 0
        end
    end

    -- Returns how the card is put on the screen when it is drawn centred: (x, y, angle, scale_x, scale_y)
    -- with (x, y) the centre of the card. With is_wobble (and the card at rest) it sways and bobs: t is the
    -- time scaled by WOBBLE_SPEED plus the card's own phase, the angle follows sin(t) and the vertical bob
    -- sin(2t), i.e. twice as fast; `nervousness` (default 1) multiplies both. The tilt is added to the
    -- angle and the zoom to the scales.
    function self:get_pose(is_wobble, nervousness)
        local angle, bob = self.tilt, 0

        if is_wobble and self.is_active then
            local amount = nervousness or 1
            local t = love.timer.getTime() * WOBBLE_SPEED + self.wobble_seed
            angle = angle + math.sin(t) * WOBBLE_ANGLE * amount
            bob = math.sin(t * 2) * WOBBLE_BOB * amount
        end

        local w, h = self.texture:getWidth(), self.texture:getHeight()

        return self.x + w * self.scaleX / 2, self.y + h * self.scaleY / 2 + bob, angle,
               self.scaleX * self.zoom, self.scaleY * self.zoom
    end

    -- Draws the card (see get_texture for the picture, get_pose for the sway). Rotation and zoom need the
    -- card centre as origin, so a swaying, zoomed or tilted card is drawn at the centre with origin
    -- (w/2, h/2); any other card plainly at its corner. Flying cards are drawn without wobble so their
    -- motion stays clean.
    function self:draw(is_wobble, nervousness)
        local texture = self:get_texture()

        if (is_wobble and self.is_active) or self.zoom ~= 1 or self.tilt ~= 0 then
            local x, y, angle, scale_x, scale_y = self:get_pose(is_wobble, nervousness)

            love.graphics.draw(texture, x, y, angle, scale_x, scale_y, texture:getWidth() / 2,
                texture:getHeight() / 2)
        else
            love.graphics.draw(texture, self.x, self.y, 0, self.scaleX, self.scaleY)
        end
    end

    -- True if (x, y) is on the card and the card is clickable (is_active).
    function self:mousepressed(x, y)
        if x >= self.x and x <= self.x + self.texture:getWidth() * self.scaleX and
           y >= self.y and y <= self.y + self.texture:getHeight() * self.scaleY then
            return self.is_active
        end
        return false
    end

    -- Sets the draw scale.
    function self:set_scale(scaleX, scaleY)
        self.scaleX = scaleX
        self.scaleY = scaleY
    end

    -- Sets the top-left corner.
    function self:set_position(x, y)
        self.x = x
        self.y = y
    end

    -- Returns the top-left corner x, y.
    function self:get_position()
        return self.x, self.y
    end

    -- On-screen width (texture width times scale).
    function self:get_width()
        return self.texture:getWidth() * self.scaleX
    end

    -- On-screen height (texture height times scale).
    function self:get_height()
        return self.texture:getHeight() * self.scaleY
    end

    -- Moves a hand card towards its place (target_x, target_y) for a frame of length dt. A card that has
    -- been dragged goes back at `return_speed` pixels per second until it has arrived, any other card at
    -- `speed`. While `is_dragged` the card is not moved (the mouse does that) but it is marked as returning.
    function self:move_in_hand(dt, speed, return_speed, target_x, target_y, is_dragged)
        if is_dragged then
            self.is_returning = true
            return
        end

        self:move_to(dt, self.is_returning and return_speed or speed, target_x, target_y)

        if self.x == target_x and self.y == target_y then
            self.is_returning = false
        end
    end

    -- Moves the card towards (target_x, target_y) at `speed` pixels per second for a frame of length dt.
    -- The card is inactive while moving; it becomes active again on the first call after it has arrived.
    -- It never overshoots: when the step is longer than the remaining distance it snaps to the target.
    function self:move_to(dt, speed, target_x, target_y)
        self.is_active = false
        local dx = target_x - self.x
        local dy = target_y - self.y
        local distance = math.sqrt(dx * dx + dy * dy)

        if distance > 0 then
            local move_distance = speed * dt
            if move_distance >= distance then
                self.x = target_x
                self.y = target_y
            else
                self.x = self.x + (dx / distance) * move_distance
                self.y = self.y + (dy / distance) * move_distance
            end
        else 
            self.is_active = true
        end
    end

    -- Ordering used to sort hands and runs: by rank (A low ... K high), ties by suit (diamond, club, heart,
    -- spade). Only the order between different cards matters, not the exact numbers.
    function self:is_lesser_than(other_card)
        local rank_order = {["A"]=1, ["2"]=2, ["3"]=3, ["4"]=4, ["5"]=5, ["6"]=6, ["7"]=7, ["8"]=8, ["9"]=9, ["10"]=10, ["J"]=11, ["Q"]=12, ["K"]=13}
        local suit_order = {["club"]=2, ["diamond"]=1, ["heart"]=3, ["spade"]=4}

        if rank_order[self.rank] < rank_order[other_card.rank] then
            return true
        elseif rank_order[self.rank] == rank_order[other_card.rank] then
            return suit_order[self.suit] < suit_order[other_card.suit]
        end

        return false
    end

    return self
end

return Card