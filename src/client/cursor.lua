-- The mouse cursor of the game (client side): which picture stands for the mouse. In the horror atmosphere it
-- is the small eye (client/horror/cursor.lua), in the unicorn one the horn (client/unicorn/horn.lua), in the
-- standard one (and whenever the player asks for the standard cursor in the settings) the ordinary system
-- arrow. While a picture is shown the system cursor is hidden. main.lua calls update every frame, press and
-- release at the mouse buttons and draw last, over everything (the picture goes through the screen effect
-- with the rest).

local love = require "love"
local atmosphere = require "client/atmosphere"
local eye = require "client/horror/cursor"
local horn = require "client/unicorn/horn"

local cursor = {}

-- Whether the player wants the themed cursor of the atmosphere rather than the standard arrow: the choice of
-- the settings screen.
cursor.is_themed = true

-- The last state of the system cursor (true = hidden).
local is_system_cursor_hidden = false

-- Returns what stands for the mouse now: "eye", "horn" or nil (the system arrow).
function cursor.get_kind()
    if not cursor.is_themed then return nil end

    local mode = atmosphere.get()
    if mode == "horror" then return "eye" end
    if mode == "unicorn" then return "horn" end

    return nil
end

-- True while a picture replaces the arrow.
function cursor.is_active()
    return cursor.get_kind() ~= nil
end

-- A mouse button went down (the eye shuts while any button is held).
function cursor.press(button)
    eye.press(button)
end

-- A mouse button went up.
function cursor.release(button)
    eye.release(button)
end

-- Forgets every held button (the window lost the focus, so the releases will never arrive).
function cursor.release_all()
    eye.release_all()
end

-- Per frame (dt in seconds): moves the lid of the eye on and hides or shows the system cursor to match the
-- atmosphere (it is only set when it changes).
function cursor.update(dt)
    eye.update(dt)

    local should_hide = cursor.is_active()

    if should_hide ~= is_system_cursor_hidden then
        is_system_cursor_hidden = should_hide
        love.mouse.setVisible(not should_hide)
    end
end

-- Draws the picture of the cursor, if there is one and the mouse is over the window, at the mouse position.
function cursor.draw()
    if not love.window.hasMouseFocus() then return end

    local kind = cursor.get_kind()

    if kind == "eye" then
        eye.draw()
    elseif kind == "horn" then
        horn.draw()
    end
end

return cursor
