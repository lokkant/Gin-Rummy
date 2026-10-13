-- Shadows of the cards (client side). One light hangs above the middle of the table, over its top edge; every
-- card throws a soft dark copy of itself away from that light. The higher a card is above the cloth, the
-- farther the shadow lies from it and the wider and fainter it is: a card at rest has a thin contact shadow,
-- a lifted, hovered or dragged card floats. Altitudes are in card heights. Drawn by the scenes right before
-- each card, so the shadow falls on the table and on the cards under it, never on the card itself.

local love = require "love"

local shadows = {}

-- Set to false to draw no shadows (the settings screen).
shadows.enabled = true

-- Position of the light as fractions of the window width and height (above the top edge of the window).
local LIGHT_X = 0.5
local LIGHT_Y = -0.35

-- Shadow shift away from the light, in card heights: that of a card at rest and the extra one per unit of
-- altitude.
local REST_SHIFT = 0.012
local SHIFT_PER_ALTITUDE = 0.6

-- Widening of the shadow (share of the card size): at rest and the extra one per unit of altitude.
local REST_SPREAD = 0.006
local SPREAD_PER_ALTITUDE = 0.12

-- Opacity of the shadow of a card at rest and the share of it lost at the highest altitude.
local SHADOW_ALPHA = 0.5
local ALPHA_LOSS = 0.45

-- The shadow is a stack of this many silhouettes growing in size, which looks like a blurred edge.
local LAYERS = 4

-- Highest altitude that counts (card heights); how much altitude one unit of zoom (card.zoom - 1) stands
-- for: a hovered card (zoom up) floats a little, a dragged one (zoom up more) clearly; and the altitude
-- of a card in flight.
local MAX_ALTITUDE = 0.4
local ZOOM_ALTITUDE = 1.6
shadows.FLIGHT_ALTITUDE = 0.1

-- Returns the altitude of a card in card heights: how far it is lifted above its place (card.lift, set by
-- its owner) plus what its zoom adds, kept between 0 and MAX_ALTITUDE.
function shadows.get_altitude(card)
    local height = card.texture:getHeight() * card.scaleY
    local altitude = card.lift / height + (card.zoom - 1) * ZOOM_ALTITUDE

    return math.max(0, math.min(MAX_ALTITUDE, altitude))
end

-- Draws the shadow of a picture: `texture` with its centre at (cx, cy), turned by `angle` and scaled by
-- (sx, sy), floating at `altitude` card heights. The previous shader and colour are restored.
function shadows.draw_texture(texture, cx, cy, angle, sx, sy, altitude)
    if not shadows.enabled then return end

    local light_x = LIGHT_X * love.graphics.getWidth()
    local light_y = LIGHT_Y * love.graphics.getHeight()
    local dx, dy = cx - light_x, cy - light_y
    local length = math.sqrt(dx * dx + dy * dy)

    -- straight down for a card right under the light
    if length < 1 then
        dx, dy = 0, 1
    else
        dx, dy = dx / length, dy / length
    end

    local w, h = texture:getWidth(), texture:getHeight()
    local shift = (REST_SHIFT + altitude * SHIFT_PER_ALTITUDE) * h * sy
    local spread = REST_SPREAD + altitude * SPREAD_PER_ALTITUDE
    local alpha = SHADOW_ALPHA * (1 - ALPHA_LOSS * altitude / MAX_ALTITUDE)

    local previous_shader = love.graphics.getShader()
    local r, g, b, a = love.graphics.getColor()
    love.graphics.setShader()

    for layer = 1, LAYERS do
        local grow = 1 + spread * 2 * layer / LAYERS

        love.graphics.setColor(0, 0, 0, alpha / LAYERS)
        love.graphics.draw(texture, cx + dx * shift, cy + dy * shift, angle, sx * grow, sy * grow, w / 2, h / 2)
    end

    love.graphics.setColor(r, g, b, a)
    love.graphics.setShader(previous_shader)
end

-- Draws the shadow of a card exactly where and how card:draw(is_wobble, nervousness) puts the card (same
-- sway, zoom and tilt). `altitude` (card heights) overrides the one worked out from the card.
function shadows.draw(card, is_wobble, nervousness, altitude)
    if not shadows.enabled then return end

    local cx, cy, angle, sx, sy = card:get_pose(is_wobble, nervousness)

    shadows.draw_texture(card.texture, cx, cy, angle, sx, sy, altitude or shadows.get_altitude(card))
end

return shadows
