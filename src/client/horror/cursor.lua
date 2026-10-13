-- The mouse cursor of the horror mode (client side): a small pixel-art eye instead of the arrow. It looks
-- straight at the player and shuts while a mouse button is held down (a quick click is a blink: it stays
-- shut for at least MIN_CLOSED_TIME). It is drawn pixel by pixel into a tiny image and enlarged with the
-- nearest filter, like the big eye (client/horror/eye.lua) and the card art. The ordinary system cursor is
-- hidden while the eye is shown (the settings screen can bring the arrow back). main.lua calls update
-- every frame, press and release at the mouse buttons and draw last, over everything (the picture goes
-- through the screen effect with the rest).

local love = require "love"
local horror = require "client/horror"
local layout = require "client/layout"

local cursor = {}

-- Size of the picture in its own pixels and its centre (the point that clicks).
local WIDTH = 15
local HEIGHT = 9
local CENTER_X = 7
local CENTER_Y = 4

-- Half height of the opening in the middle column when the eye is fully open (it shrinks to 0 towards the
-- corners, which gives the almond) and the radii of the iris and of the pupil.
local OPENING_HEIGHT = 3.6
local IRIS_RADIUS = 2.6
local PUPIL_RADIUS = 1.1

-- How fast the lid goes down and comes up again (the share of the opening per second) and how long the eye
-- stays shut after a press at the very least, in seconds, so that even a very quick click shows.
local CLOSE_SPEED = 14
local OPEN_SPEED = 9
local MIN_CLOSED_TIME = 0.12

-- How many screen pixels one pixel of the picture takes in a window of the reference size (see
-- layout.get_size_factor); the real number is rounded to a whole one so the pixels stay square and sharp.
local PIXEL_SIZE = 2

-- Colours of the picture, RGBA.
local OUTLINE = {0.08, 0.03, 0.03, 1}
local WHITE = {0.92, 0.9, 0.84, 1}
local VESSEL = {0.75, 0.22, 0.2, 1}
local IRIS = {0.55, 0.62, 0.52, 1}
local IRIS_EDGE = {0.3, 0.38, 0.3, 1}
local PUPIL = {0.02, 0.02, 0.02, 1}
local TRANSPARENT = {0, 0, 0, 0}

-- How open the eye is now (0 = shut .. 1 = wide open), the mouse buttons that are held down now (button ->
-- true) and the seconds the eye still has to stay shut after the last press.
local openness = 1
local held_buttons = {}
local closed_time_left = 0
-- The image data and the image that shows it (made once), and the last state of the system cursor.
local data
local image
local is_system_cursor_hidden = false

-- A mouse button went down: the eye shuts and stays shut while any button is held.
function cursor.press(button)
    held_buttons[button] = true
    closed_time_left = MIN_CLOSED_TIME
end

-- A mouse button went up: when no other is held the eye opens again.
function cursor.release(button)
    held_buttons[button] = nil
end

-- Forgets every held button (the window lost the focus, so the releases will never arrive).
function cursor.release_all()
    held_buttons = {}
end

-- Returns how open the eye is now, 0 (shut) .. 1 (wide open).
function cursor.get_openness()
    return openness
end

-- Whether the player wants the themed cursor (the eye) rather than the standard arrow: the choice of the
-- settings screen. The eye only shows in the horror mode anyway.
cursor.is_themed = true

-- True while the eye replaces the arrow: the unsettling effects are on and the player did not ask for the
-- standard cursor.
function cursor.is_active()
    return cursor.is_themed and horror.is_master_on()
end

-- Per frame (dt in seconds): moves the lid (down while a button is held or the minimum time has not passed,
-- else up) and hides or shows the system cursor to match the mode (it is only set when it changes).
function cursor.update(dt)
    closed_time_left = math.max(0, closed_time_left - dt)

    if next(held_buttons) ~= nil or closed_time_left > 0 then
        openness = math.max(0, openness - CLOSE_SPEED * dt)
    else
        openness = math.min(1, openness + OPEN_SPEED * dt)
    end

    local should_hide = cursor.is_active()

    if should_hide ~= is_system_cursor_hidden then
        is_system_cursor_hidden = should_hide
        love.mouse.setVisible(not should_hide)
    end
end

-- Makes the picture of an eye that is `openness` (0..1) open in the image data. A pixel is white inside the
-- almond opening, dark on its edge; the iris and the pupil sit in the middle; two thin red vessels run from
-- the corners. A shut eye is a dark line.
local function paint(openness)
    local half_height = OPENING_HEIGHT * openness

    for y = 0, HEIGHT - 1 do
        for x = 0, WIDTH - 1 do
            local dx, dy = x - CENTER_X, y - CENTER_Y
            local relative = math.abs(dx) / (CENTER_X + 0.5)
            local limit = half_height * (1 - relative * relative)
            local color = TRANSPARENT

            if openness < 0.12 then
                -- the shut lid: a thin line, bowed a little
                local bow = relative * relative * 1.2
                if math.abs(dy - bow) < 0.75 and relative <= 1 then color = OUTLINE end
            elseif relative <= 1 then
                local inside = math.abs(dy) <= limit
                -- the border is the row of pixels just outside the opening
                local on_border = not inside and math.abs(dy) <= limit + 1.1

                if inside then
                    local distance = math.sqrt(dx * dx + dy * dy)

                    if distance <= PUPIL_RADIUS then
                        color = PUPIL
                    elseif distance <= IRIS_RADIUS then
                        color = IRIS
                    elseif distance <= IRIS_RADIUS + 0.9 then
                        color = IRIS_EDGE
                    elseif (dy == 1 and relative > 0.55) or (dy == -1 and relative > 0.7) then
                        color = VESSEL
                    else
                        color = WHITE
                    end
                elseif on_border then
                    color = OUTLINE
                end
            end

            data:setPixel(x, y, color[1], color[2], color[3], color[4])
        end
    end
end

-- Draws the eye with its centre at the mouse position (the point that clicks), over everything. Draws
-- nothing when the eye is not in use or the mouse is not over the window. Leaves the colour white and the
-- shader off.
function cursor.draw()
    if not cursor.is_active() or not love.window.hasMouseFocus() then return end

    if image == nil then
        data = love.image.newImageData(WIDTH, HEIGHT)
        image = love.graphics.newImage(data)
        image:setFilter("nearest", "nearest")
    end

    paint(cursor.get_openness())
    image:replacePixels(data)

    local size = math.max(1, math.floor(PIXEL_SIZE * layout.get_size_factor() + 0.5))
    local x, y = love.mouse.getPosition()

    love.graphics.setShader()
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(image, math.floor(x) - CENTER_X * size, math.floor(y) - CENTER_Y * size, 0, size, size)
end

return cursor
