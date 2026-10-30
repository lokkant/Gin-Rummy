-- Small helpers shared by the screens: hit testing, a plain rounded button, sharp text, deleting the last
-- character of a typed text and the hover animation of the deck and the discard pile. Rectangles are
-- tables {x, y, w, h} in window pixels.

local love = require "love"

local ui = {}

-- How much the deck and the discard pile grow under the mouse (1.0 = normal size) and how fast
-- (scale units per second: the full change takes about a thirtieth of a second).
local HOVER_SCALE_MAX = 1.1
local HOVER_SPEED = 3.0

-- Returns true when the point (x, y) lies inside rect (edges included).
function ui.point_in_rect(x, y, rect)
    return x >= rect.x and x <= rect.x + rect.w and y >= rect.y and y <= rect.y + rect.h
end

-- Returns the next enlargement of a hoverable sprite: it grows while is_hovered and shrinks back
-- otherwise, at a speed that does not depend on the frame rate. dt is in seconds.
function ui.next_hover_scale(hover_scale, is_hovered, dt)
    if is_hovered then
        return math.min(hover_scale + HOVER_SPEED * dt, HOVER_SCALE_MAX)
    end

    return math.max(hover_scale - HOVER_SPEED * dt, 1.0)
end

-- Returns `text` without its last character. Characters are UTF-8, so one can be several bytes long (a
-- Cyrillic letter has two): the bytes of the whole character go, never half of one, which would make the
-- text impossible to draw.
function ui.remove_last_character(text)
    local start = #text

    -- bytes 0x80..0xBF continue a character that began earlier
    while start > 1 do
        local byte = string.byte(text, start)
        if byte < 0x80 or byte >= 0xC0 then break end
        start = start - 1
    end

    return string.sub(text, 1, start - 1)
end

-- Rounds a coordinate (in window units) to a whole physical pixel. On a screen with display scaling
-- (highdpi) a window unit is more than one pixel, and text drawn between two pixels is smeared over both.
function ui.snap(value)
    local dpi = love.graphics.getDPIScale()
    return math.floor(value * dpi + 0.5) / dpi
end

-- Makes love.graphics.print and love.graphics.printf draw at whole pixels: their x and y are rounded with
-- ui.snap, so text is sharp wherever the layout code puts it (centred in a rectangle, at w * 0.1, ...).
-- Does nothing when called again.
function ui.install_text_snapping()
    if ui.is_snapping_installed then return end
    ui.is_snapping_installed = true

    local print_text = love.graphics.print
    local print_wrapped = love.graphics.printf

    love.graphics.print = function(text, x, y, ...)
        if type(x) == "number" and type(y) == "number" then
            return print_text(text, ui.snap(x), ui.snap(y), ...)
        end
        return print_text(text, x, y, ...)
    end

    love.graphics.printf = function(text, x, y, limit, ...)
        if type(x) == "number" and type(y) == "number" then
            return print_wrapped(text, ui.snap(x), ui.snap(y), limit, ...)
        end
        return print_wrapped(text, x, y, limit, ...)
    end
end

-- The thickness of a button (the dark plate under its face) as a share of its height, and the least
-- thickness in pixels; how dark the plate is (a share of the colour of the face); the lightness of the line
-- along the top edge of the face and the darkness of the one along its bottom edge (alpha of white / black);
-- the corner radius; the soft shadow under the plate lies this many pixels to the right of the button and
-- this many below the plate.
local BUTTON_DEPTH_SHARE = 0.14
local BUTTON_DEPTH_MIN = 3
local PLATE_SHADE = 0.4
local FACE_LIGHT_ALPHA = 0.28
local FACE_DARK_ALPHA = 0.16
local BUTTON_RADIUS = 8
local SHADOW_OFFSET_X = 5
local SHADOW_OFFSET_Y = 2
-- How much of its thickness a button sinks while the mouse button is held on it.
local PRESS_SHARE = 0.75

-- Returns true while the left mouse button is held with the cursor on `rect` (the button looks pressed).
local function is_pressed(rect)
    if love.mouse == nil or not love.mouse.isDown(1) then return false end

    local x, y = love.mouse.getPosition()
    return ui.point_in_rect(x, y, rect)
end

-- Draws a raised rounded button with a centred one-line label in the current font; color is {r, g, b, a}
-- (alpha optional). The face sits on a darker plate under it, so the button has a thickness: the plate
-- reaches `depth` pixels below `rect` (so leave that much room under a button; the shadow lies a little
-- to the right of it and below it), the face is where `rect` is
-- and sinks onto the plate while the mouse button is held on it. A faded colour (alpha < 1) fades the plate
-- too. Resets the draw colour to white afterwards.
function ui.draw_button(rect, label, color)
    local alpha = color[4] or 1
    local depth = math.max(BUTTON_DEPTH_MIN, math.floor(rect.h * BUTTON_DEPTH_SHARE + 0.5))
    local sink = is_pressed(rect) and math.floor(depth * PRESS_SHARE + 0.5) or 0
    local face_y = rect.y + sink

    -- a soft shadow, then the plate
    love.graphics.setColor(0, 0, 0, 0.3 * alpha)
    love.graphics.rectangle("fill", rect.x + SHADOW_OFFSET_X, rect.y + depth + SHADOW_OFFSET_Y, rect.w,
                            rect.h, BUTTON_RADIUS, BUTTON_RADIUS)
    love.graphics.setColor(color[1] * PLATE_SHADE, color[2] * PLATE_SHADE, color[3] * PLATE_SHADE, alpha)
    love.graphics.rectangle("fill", rect.x, rect.y + depth, rect.w, rect.h, BUTTON_RADIUS, BUTTON_RADIUS)

    -- the face, with a light line along its top edge and a dark one along its bottom edge
    love.graphics.setColor(color[1], color[2], color[3], alpha)
    love.graphics.rectangle("fill", rect.x, face_y, rect.w, rect.h, BUTTON_RADIUS, BUTTON_RADIUS)

    local inset = BUTTON_RADIUS
    love.graphics.setColor(1, 1, 1, FACE_LIGHT_ALPHA * alpha)
    love.graphics.rectangle("fill", rect.x + inset, face_y + 2, rect.w - inset * 2, 2)
    love.graphics.setColor(0, 0, 0, FACE_DARK_ALPHA * alpha)
    love.graphics.rectangle("fill", rect.x + inset, face_y + rect.h - 4, rect.w - inset * 2, 2)

    love.graphics.setColor(1, 1, 1, 1)
    -- The capital letters sit in the middle of the line height, so centring the line centres the label.
    local font = love.graphics.getFont()
    love.graphics.printf(label, rect.x, face_y + (rect.h - font:getHeight()) / 2, rect.w, "center")
end

return ui
