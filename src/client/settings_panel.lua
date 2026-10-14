-- The settings screen (client side), drawn on top of the start menu and of the pause menu of a game: a dark
-- veil and a panel with the rows of client/settings.lua - a switch (click), a choice (click for the next,
-- right click for the previous) or a slider (click or drag) - under their section headers. A long list
-- scrolls with the mouse wheel. Every change applies at once and is saved by client/settings.lua. The owner
-- (a scene or the overlays) asks is_open and passes the mouse and keyboard events on while it is open.
-- A rect is {x, y, w, h} in window pixels.

local love = require "love"
local ui = require "ui"
local sounds = require "client/sounds"
local settings = require "client/settings"

local panel = {}

-- Sizes in pixels: the widest the panel gets, the margin around it, the room above and below the rows, the
-- height of a row and of a section header, the width of the control at the right end of a row, the height
-- of the slider's track and the room right of it for the percentage.
local MAX_WIDTH = 780
local MARGIN = 20
local HEADER_HEIGHT = 84
local FOOTER_HEIGHT = 84
local ROW_HEIGHT = 46
local SECTION_HEIGHT = 46
local CONTROL_WIDTH = 270
local TRACK_HEIGHT = 8
local VALUE_WIDTH = 70
-- How far one step of the mouse wheel scrolls the list.
local SCROLL_STEP = 46

-- Size of the BACK and RESET buttons and the gap between them.
local BACK_WIDTH = 200
local RESET_WIDTH = 300
local BACK_HEIGHT = 50
local BUTTON_GAP = 24

-- Colours, RGBA.
local PANEL_COLOR = {0.08, 0.1, 0.09, 0.96}
local ON_COLOR = {0.3, 0.6, 0.3, 1}
local OFF_COLOR = {0.3, 0.3, 0.3, 1}
local CHOICE_COLOR = {0.25, 0.4, 0.65, 1}
local TRACK_COLOR = {0.3, 0.3, 0.3, 1}
local FILL_COLOR = {0.3, 0.6, 0.3, 1}
local SECTION_COLOR = {1, 0.85, 0.1, 1}
local RESET_COLOR = {0.6, 0.2, 0.2, 1}

local is_open = false
-- How far the list is scrolled (pixels), the slider row being dragged (nil when none) and the fonts.
local scroll = 0
local dragged_row
local fonts

-- Makes the fonts once.
local function load_fonts()
    if fonts == nil then
        fonts = {
            title = love.graphics.newFont("ArchivoBlack-Regular.ttf", 32),
            row = love.graphics.newFont("ArchivoBlack-Regular.ttf", 20),
            small = love.graphics.newFont("ArchivoBlack-Regular.ttf", 16)
        }
    end
end

-- Returns the geometry of the panel for the current window: the panel rect, the rect of the visible part of
-- the list, the BACK button, the RESET TO DEFAULTS button (left of it) and the height of the whole list.
local function get_geometry()
    local w, h = love.graphics.getDimensions()
    local panel_width = math.min(MAX_WIDTH, w - MARGIN * 2)
    local panel_rect = {x = (w - panel_width) / 2, y = MARGIN, w = panel_width, h = h - MARGIN * 2}

    local list = {x = panel_rect.x, y = panel_rect.y + HEADER_HEIGHT, w = panel_rect.w,
                  h = panel_rect.h - HEADER_HEIGHT - FOOTER_HEIGHT}
    local buttons_x = w / 2 - (RESET_WIDTH + BUTTON_GAP + BACK_WIDTH) / 2
    local buttons_y = panel_rect.y + panel_rect.h - FOOTER_HEIGHT + 14
    local reset = {x = buttons_x, y = buttons_y, w = RESET_WIDTH, h = BACK_HEIGHT}
    local back = {x = buttons_x + RESET_WIDTH + BUTTON_GAP, y = buttons_y, w = BACK_WIDTH, h = BACK_HEIGHT}

    local content = 0
    for _, row in ipairs(settings.ROWS) do
        content = content + (row.title and SECTION_HEIGHT or ROW_HEIGHT)
    end

    return panel_rect, list, back, content, reset
end

-- Keeps the scroll between the top and what the list needs to show its last row.
local function clamp_scroll(list, content)
    scroll = math.max(0, math.min(scroll, math.max(0, content - list.h)))
end

-- Returns the control rect of the row that begins `offset` pixels down the list (scrolled by `scroll`).
local function get_control_rect(list, offset)
    return {x = list.x + list.w - CONTROL_WIDTH - 24, y = list.y + offset - scroll + 5, w = CONTROL_WIDTH,
            h = ROW_HEIGHT - 10}
end

-- Calls fn(row, offset) for every row of settings.ROWS with its distance from the top of the list.
local function each_row(fn)
    local offset = 0
    for _, row in ipairs(settings.ROWS) do
        fn(row, offset)
        offset = offset + (row.title and SECTION_HEIGHT or ROW_HEIGHT)
    end
end

-- Returns the rect of the track of a slider whose control is `rect`: the control without the room for the
-- percentage at its right end.
local function get_track(rect)
    return {x = rect.x, y = rect.y + (rect.h - TRACK_HEIGHT) / 2, w = rect.w - VALUE_WIDTH, h = TRACK_HEIGHT}
end

-- Sets a slider row from the position x on its track (without saving, see mousereleased).
local function set_slider(row, rect, x)
    local track = get_track(rect)
    local fraction = math.max(0, math.min(1, (x - track.x) / track.w))

    settings.set(row, row.min + (row.max - row.min) * fraction, true)
end

-- Opens the screen (from the top of the list).
function panel.open()
    is_open = true
    scroll = 0
    dragged_row = nil
end

-- Closes the screen.
function panel.close()
    is_open = false
    dragged_row = nil
end

-- True while the screen is shown.
function panel.is_open()
    return is_open
end

-- Handles a press of a mouse button on the open screen and returns true (it swallows every click): BACK
-- closes the screen, RESET TO DEFAULTS puts every setting back; the left button flips a switch, moves a
-- choice on and starts a slider; the right button moves a choice back.
function panel.mousepressed(x, y, button)
    if not is_open then return false end

    local _, list, back, content, reset = get_geometry()
    clamp_scroll(list, content)

    if button == 1 and ui.point_in_rect(x, y, back) then
        sounds.play_click()
        panel.close()
        return true
    end

    if button == 1 and ui.point_in_rect(x, y, reset) then
        sounds.play_click()
        settings.reset_to_defaults()
        return true
    end

    if (button ~= 1 and button ~= 2) or not ui.point_in_rect(x, y, list) then return true end

    each_row(function(row, offset)
        if row.title then return end

        local rect = get_control_rect(list, offset)
        if not ui.point_in_rect(x, y, rect) or not settings.is_available(row) then return end

        if row.kind == "toggle" and button == 1 then
            sounds.play_click()
            settings.set(row, not row.get())
        elseif row.kind == "choice" then
            sounds.play_click()

            local index = 1
            for i, choice in ipairs(row.choices) do
                if choice == row.get() then index = i end
            end

            local step = button == 1 and 1 or -1
            settings.set(row, row.choices[(index - 1 + step) % #row.choices + 1])
        elseif row.kind == "slider" and button == 1 then
            dragged_row = row
            set_slider(row, rect, x)
        end
    end)

    return true
end

-- A dragged slider follows the mouse.
function panel.mousemoved(x, y)
    if not is_open or dragged_row == nil then return end

    local _, list = get_geometry()

    each_row(function(row, offset)
        if row == dragged_row then set_slider(row, get_control_rect(list, offset), x) end
    end)
end

-- Letting go of a slider saves its value.
function panel.mousereleased(x, y, button)
    if dragged_row ~= nil and button == 1 then
        dragged_row = nil
        settings.save()
    end
end

-- The mouse wheel scrolls the list.
function panel.wheelmoved(dy)
    if not is_open then return end

    local _, list, _, content = get_geometry()
    scroll = scroll - dy * SCROLL_STEP
    clamp_scroll(list, content)
end

-- ESC closes the screen; returns true when the key was used.
function panel.keypressed(key)
    if is_open and key == "escape" then
        panel.close()
        return true
    end

    return false
end

-- Returns the text a row's control shows: ON / OFF, the chosen word or the percentage of a slider.
local function get_value_text(row)
    local value = row.get()

    if row.kind == "toggle" then
        return value and "ON" or "OFF"
    elseif row.kind == "choice" then
        return string.upper(value)
    end

    return string.format("%d%%", math.floor((value - row.min) / (row.max - row.min) * 100 + 0.5))
end

-- Draws the control of one row in `rect` (dimmed when the row is not available now).
local function draw_control(row, rect)
    local is_dimmed = not settings.is_available(row)
    local fade = is_dimmed and 0.35 or 1

    if row.kind == "toggle" then
        local color = row.get() and ON_COLOR or OFF_COLOR
        ui.draw_button(rect, get_value_text(row), {color[1], color[2], color[3], fade})
    elseif row.kind == "choice" then
        ui.draw_button(rect, get_value_text(row), {CHOICE_COLOR[1], CHOICE_COLOR[2], CHOICE_COLOR[3], fade})
    else
        local track = get_track(rect)
        local fraction = (row.get() - row.min) / (row.max - row.min)

        love.graphics.setColor(TRACK_COLOR[1], TRACK_COLOR[2], TRACK_COLOR[3], fade)
        love.graphics.rectangle("fill", track.x, track.y, track.w, track.h, 4, 4)
        love.graphics.setColor(FILL_COLOR[1], FILL_COLOR[2], FILL_COLOR[3], fade)
        love.graphics.rectangle("fill", track.x, track.y, track.w * fraction, track.h, 4, 4)
        love.graphics.setColor(1, 1, 1, fade)
        love.graphics.circle("fill", track.x + track.w * fraction, track.y + track.h / 2, 10)

        love.graphics.setFont(fonts.small)
        love.graphics.printf(get_value_text(row), rect.x + rect.w - 56,
                             rect.y + (rect.h - fonts.small:getHeight()) / 2, 56, "right")
    end
end

-- Draws the open screen: veil, panel, title, the visible rows (clipped to the list), a thin scroll bar, the
-- BACK and RESET TO DEFAULTS buttons. Draws nothing while it is closed.
function panel.draw()
    if not is_open then return end

    load_fonts()

    local panel_rect, list, back, content, reset = get_geometry()
    clamp_scroll(list, content)

    local w, h = love.graphics.getDimensions()
    love.graphics.setColor(0, 0, 0, 0.8)
    love.graphics.rectangle("fill", 0, 0, w, h)

    love.graphics.setColor(PANEL_COLOR)
    love.graphics.rectangle("fill", panel_rect.x, panel_rect.y, panel_rect.w, panel_rect.h, 12, 12)

    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setFont(fonts.title)
    love.graphics.printf("SETTINGS", panel_rect.x, panel_rect.y + 24, panel_rect.w, "center")

    love.graphics.setScissor(list.x, list.y, list.w, list.h)

    each_row(function(row, offset)
        local top = list.y + offset - scroll
        if top + ROW_HEIGHT < list.y or top > list.y + list.h then return end

        love.graphics.setFont(fonts.row)

        if row.title then
            love.graphics.setColor(SECTION_COLOR)
            love.graphics.print(row.title, list.x + 24, top + SECTION_HEIGHT - fonts.row:getHeight() - 8)
        else
            love.graphics.setColor(1, 1, 1, settings.is_available(row) and 1 or 0.35)
            love.graphics.print(row.label, list.x + 24, top + (ROW_HEIGHT - fonts.row:getHeight()) / 2)
            love.graphics.setFont(fonts.row)
            draw_control(row, get_control_rect(list, offset))
        end
    end)

    love.graphics.setScissor()

    if content > list.h then
        local bar_height = list.h * list.h / content
        local bar_y = list.y + (list.h - bar_height) * scroll / (content - list.h)

        love.graphics.setColor(1, 1, 1, 0.25)
        love.graphics.rectangle("fill", list.x + list.w - 10, bar_y, 4, bar_height, 2, 2)
    end

    love.graphics.setFont(fonts.row)
    ui.draw_button(reset, "RESET TO DEFAULTS", RESET_COLOR)
    ui.draw_button(back, "BACK", OFF_COLOR)

    love.graphics.setColor(1, 1, 1, 1)
end

return panel
