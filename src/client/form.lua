-- A simple vertical form (client side) for the host screen: rows with a label on the left and a control on
-- the right - a number field that is typed into, a slider that is dragged, a check box or a choice that is
-- clicked - plus section headers and warnings. The form scrolls with the mouse wheel when the rows do not
-- fit. Used by scenes/host_setup.lua, which passes the mouse moves and releases on for the sliders. A row is
-- a table:
--   {kind = "header", label}
--   {kind = "number", key, label, text, min, max, integer}          text is what is typed
--   {kind = "slider", key, label, value, min, max, integer, unit}   unit (like " s") follows the number
--   {kind = "checkbox", key, label, value}                          value is true or false
--   {kind = "choice", key, label, choices, index}                   choices = {{value, text}, ...}; a click
--                                                                   moves on to the next one
--   {kind = "warning", label, is_shown}                             red text, only while is_shown(form)
-- A checkbox or a choice may have `enabled_by` = the key of a checkbox: while that one is off the row is
-- dimmed and a click on it does nothing.

local love = require "love"
local ui = require "ui"

local form = {}

-- Height of a row and the gap kept around its control, in pixels.
local ROW_HEIGHT = 40
local CONTROL_PADDING = 4
-- Share of the form's width taken by the controls (the labels get the rest).
local CONTROL_SHARE = 0.34
-- The room kept at the right end of a slider's control for the number, and the height of its track.
local SLIDER_VALUE_WIDTH = 70
local SLIDER_TRACK_HEIGHT = 8
-- Longest text a number field accepts.
local MAX_NUMBER_LENGTH = 12
-- Seconds of one blink of the caret.
local CARET_PERIOD = 1.0

local FIELD_COLOR = {0.2, 0.2, 0.2}
local FIELD_FOCUS_COLOR = {0.28, 0.28, 0.38}
local FIELD_BORDER_COLOR = {0.8, 0.8, 0.8}
local BAD_COLOR = {0.9, 0.3, 0.3}
local HEADER_COLOR = {1, 0.85, 0.4}
local SLIDER_TRACK_COLOR = {0.3, 0.3, 0.3, 1}
local SLIDER_FILL_COLOR = {0.3, 0.6, 0.3, 1}
local CHECK_COLOR = {0.6, 0.9, 0.6}

-- Creates a form from a list of rows. fonts = {label, field}: the fonts of the labels and of the controls.
function form.new(rows, fonts)
    return {rows = rows, fonts = fonts, focus = nil, fresh = false, scroll = 0, dragging = nil,
            area = {x = 0, y = 0, w = 100, h = 100}}
end

-- Sets the rectangle {x, y, w, h} the form occupies on the screen (call again after a resize).
function form.set_area(self, area)
    self.area = area
    form.clamp_scroll(self)
end

-- Total height of all rows.
local function get_content_height(self)
    return #self.rows * ROW_HEIGHT
end

-- Keeps the scroll position inside the content.
function form.clamp_scroll(self)
    local max_scroll = math.max(0, get_content_height(self) - self.area.h)
    self.scroll = math.max(0, math.min(max_scroll, self.scroll))
end

-- Returns the rectangle of row i's control on the screen.
local function get_control_rect(self, i)
    local area = self.area
    local width = area.w * CONTROL_SHARE
    local y = area.y + (i - 1) * ROW_HEIGHT - self.scroll

    return {x = area.x + area.w - width, y = y + CONTROL_PADDING, w = width,
            h = ROW_HEIGHT - 2 * CONTROL_PADDING}
end

-- Returns the number a number row holds, or nil and a message when the text is not a usable value.
local function read_number(row)
    local value = tonumber(row.text)
    if value == nil then return nil, row.label .. ": type a number" end

    if row.integer and value ~= math.floor(value) then
        return nil, row.label .. ": must be a whole number"
    end

    if (row.min and value < row.min) or (row.max and value > row.max) then
        return nil, string.format("%s: must be between %s and %s", row.label, row.min, row.max)
    end

    return value
end

-- Returns the rect of the track of a slider whose control is `rect` (the control without the room for the
-- number).
local function get_track(rect)
    return {x = rect.x, y = rect.y + (rect.h - SLIDER_TRACK_HEIGHT) / 2, w = rect.w - SLIDER_VALUE_WIDTH,
            h = SLIDER_TRACK_HEIGHT}
end

-- Sets a slider row from the horizontal position x on its track: the value is rounded (to whole numbers for
-- an integer slider, else to two decimals) and kept between the limits of the slider.
local function set_slider_from_x(row, rect, x)
    local track = get_track(rect)
    local fraction = math.max(0, math.min(1, (x - track.x) / track.w))
    local value = row.min + (row.max - row.min) * fraction

    if row.integer then
        value = math.floor(value + 0.5)
    else
        value = math.floor(value * 100 + 0.5) / 100
    end

    row.value = math.max(row.min, math.min(row.max, value))
end

-- Returns the value of a row that is clicked: the checkbox's true / false or the value of the chosen entry.
local function get_clicked_value(row)
    if row.kind == "checkbox" then return row.value end

    return row.choices[row.index].value
end

-- True while the row may be used: it has no `enabled_by` or the checkbox it names is on.
local function is_enabled(self, row)
    if row.enabled_by == nil then return true end

    for _, other in ipairs(self.rows) do
        if other.key == row.enabled_by then return other.value == true end
    end

    return true
end

-- Returns the row with the given key, or nil.
function form.find_row(self, key)
    for _, row in ipairs(self.rows) do
        if row.key == key then return row end
    end
    return nil
end

-- Returns the value of the row with this key: a number (nil when the typed text is not valid; a slider always
-- has one), true or false for a checkbox, the value of the chosen entry for a choice.
function form.get_value(self, key)
    local row = form.find_row(self, key)
    if row == nil then return nil end

    if row.kind == "slider" then return row.value end
    if row.kind == "checkbox" or row.kind == "choice" then return get_clicked_value(row) end
    return (read_number(row))
end

-- Puts a value into the row with this key (a number is shown as text; a value outside the limits of a
-- slider widens them, so that a value that was set is never changed by merely showing it).
function form.set_value(self, key, value)
    local row = form.find_row(self, key)
    if row == nil then return end

    if row.kind == "slider" then
        row.value = value
        row.min = math.min(row.min, value)
        row.max = math.max(row.max, value)
    elseif row.kind == "checkbox" then
        row.value = value == true
    elseif row.kind == "choice" then
        for i, choice in ipairs(row.choices) do
            if choice.value == value then row.index = i end
        end
    else
        row.text = value == math.floor(value) and string.format("%d", value) or string.format("%.10g", value)
    end
end

-- Reads every number, slider, checkbox and choice of the form into a table key -> value. Returns nil and a
-- message for the player when a number is not valid (the first bad field gets the focus).
function form.read_values(self)
    local values = {}

    for i, row in ipairs(self.rows) do
        if row.kind == "number" then
            local value, problem = read_number(row)
            if value == nil then
                form.focus_row(self, i)
                return nil, problem
            end
            values[row.key] = value
        elseif row.kind == "slider" then
            values[row.key] = row.value
        elseif row.kind == "checkbox" or row.kind == "choice" then
            values[row.key] = get_clicked_value(row)
        end
    end

    return values
end

-- Gives the focus to row i if it is a number field, and scrolls it into view.
function form.focus_row(self, i)
    local row = self.rows[i]

    if row ~= nil and row.kind == "number" then
        self.focus = i
        self.fresh = true

        local top = (i - 1) * ROW_HEIGHT
        if top < self.scroll then
            self.scroll = top
        elseif top + ROW_HEIGHT > self.scroll + self.area.h then
            self.scroll = top + ROW_HEIGHT - self.area.h
        end
        form.clamp_scroll(self)
    else
        self.focus = nil
    end
end

-- Moves the focus to the next (step = 1) or previous (step = -1) number field.
local function move_focus(self, step)
    local start = self.focus or (step > 0 and 0 or #self.rows + 1)

    for i = start + step, step > 0 and #self.rows or 1, step do
        if self.rows[i].kind == "number" then
            form.focus_row(self, i)
            return
        end
    end
end

-- Left click: focuses a number field, sets a slider and starts dragging it, switches a checkbox or moves a
-- choice on. Returns true when the click was on the form's area.
function form.mousepressed(self, x, y, button)
    local area = self.area
    if x < area.x or x > area.x + area.w or y < area.y or y > area.y + area.h then return false end
    if button ~= 1 then return true end

    for i, row in ipairs(self.rows) do
        local rect = get_control_rect(self, i)

        if row.kind ~= "header" and row.kind ~= "warning" and ui.point_in_rect(x, y, rect) then
            if row.kind == "slider" then
                set_slider_from_x(row, rect, x)
                self.dragging = i
                self.focus = nil
            elseif row.kind == "checkbox" or row.kind == "choice" then
                self.focus = nil

                if is_enabled(self, row) then
                    if row.kind == "checkbox" then
                        row.value = not row.value
                    else
                        row.index = row.index % #row.choices + 1
                    end
                end
            else
                form.focus_row(self, i)
            end

            return true
        end
    end

    self.focus = nil
    return true
end

-- A dragged slider follows the mouse.
function form.mousemoved(self, x, y)
    local row = self.dragging and self.rows[self.dragging]

    if row ~= nil then
        set_slider_from_x(row, get_control_rect(self, self.dragging), x)
    end
end

-- Letting go of the button ends the drag of a slider.
function form.mousereleased(self, x, y, button)
    if button == 1 then self.dragging = nil end
end

-- Typed digits go into the focused number field; the first character typed after the focus arrived replaces
-- the old text.
function form.textinput(self, t)
    local row = self.focus and self.rows[self.focus]
    if row == nil then return end

    local accepted = {}
    for character in t:gmatch(".") do
        if character:match("[%d%.%-]") then table.insert(accepted, character) end
    end
    if #accepted == 0 then return end

    local text = self.fresh and "" or row.text
    self.fresh = false

    row.text = string.sub(text .. table.concat(accepted), 1, MAX_NUMBER_LENGTH)
end

-- Backspace edits the focused field (Ctrl+Backspace clears it), Tab / Down / Enter go to the next field and
-- Shift+Tab / Up to the previous one, Ctrl+V pastes. Returns true when the key was used.
function form.keypressed(self, key)
    local row = self.focus and self.rows[self.focus]
    local ctrl_down = love.keyboard.isDown("lctrl") or love.keyboard.isDown("rctrl")
    local shift_down = love.keyboard.isDown("lshift") or love.keyboard.isDown("rshift")

    if key == "tab" then
        move_focus(self, shift_down and -1 or 1)
        return true
    elseif key == "down" or key == "return" or key == "kpenter" then
        if row == nil and key ~= "down" then return false end
        move_focus(self, 1)
        return true
    elseif key == "up" then
        move_focus(self, -1)
        return true
    end

    if row == nil then return false end

    if key == "backspace" then
        if ctrl_down or self.fresh then
            row.text = ""
        else
            row.text = ui.remove_last_character(row.text)
        end
        self.fresh = false
        return true
    elseif key == "v" and ctrl_down then
        form.textinput(self, love.system.getClipboardText() or "")
        return true
    end

    return false
end

-- Mouse wheel scrolls the rows (dy > 0 = up).
function form.wheelmoved(self, dy)
    self.scroll = self.scroll - dy * ROW_HEIGHT
    form.clamp_scroll(self)
end

-- Draws one control into its rectangle.
local function draw_control(self, i, row, rect)
    love.graphics.setFont(self.fonts.field)

    if row.kind == "checkbox" then
        local size = rect.h
        local box = {x = rect.x + rect.w - size, y = rect.y, w = size, h = size}
        local alpha = is_enabled(self, row) and 1 or 0.35

        love.graphics.setColor(FIELD_COLOR[1], FIELD_COLOR[2], FIELD_COLOR[3], alpha)
        love.graphics.rectangle("fill", box.x, box.y, box.w, box.h)
        love.graphics.setColor(FIELD_BORDER_COLOR[1], FIELD_BORDER_COLOR[2], FIELD_BORDER_COLOR[3], alpha)
        love.graphics.rectangle("line", box.x, box.y, box.w, box.h)

        if row.value then
            love.graphics.setColor(CHECK_COLOR[1], CHECK_COLOR[2], CHECK_COLOR[3], alpha)
            love.graphics.setLineWidth(4)
            love.graphics.line(box.x + size * 0.2, box.y + size * 0.55, box.x + size * 0.42,
                               box.y + size * 0.78, box.x + size * 0.82, box.y + size * 0.22)
            love.graphics.setLineWidth(1)
        end
    elseif row.kind == "choice" then
        local alpha = is_enabled(self, row) and 1 or 0.35

        love.graphics.setColor(FIELD_COLOR[1], FIELD_COLOR[2], FIELD_COLOR[3], alpha)
        love.graphics.rectangle("fill", rect.x, rect.y, rect.w, rect.h)
        love.graphics.setColor(FIELD_BORDER_COLOR[1], FIELD_BORDER_COLOR[2], FIELD_BORDER_COLOR[3], alpha)
        love.graphics.rectangle("line", rect.x, rect.y, rect.w, rect.h)
        love.graphics.setColor(1, 1, 1, alpha)
        local text_y = rect.y + (rect.h - self.fonts.field:getHeight()) / 2

        love.graphics.printf(row.choices[row.index].text, rect.x, text_y, rect.w, "center")
    elseif row.kind == "slider" then
        local track = get_track(rect)
        local fraction = row.max > row.min and (row.value - row.min) / (row.max - row.min) or 0
        local text = row.integer and string.format("%d", row.value) or string.format("%.2f", row.value)

        love.graphics.setColor(SLIDER_TRACK_COLOR)
        love.graphics.rectangle("fill", track.x, track.y, track.w, track.h, 4, 4)
        love.graphics.setColor(SLIDER_FILL_COLOR)
        love.graphics.rectangle("fill", track.x, track.y, track.w * fraction, track.h, 4, 4)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.circle("fill", track.x + track.w * fraction, track.y + track.h / 2, 10)

        love.graphics.printf(text .. (row.unit or ""), rect.x + rect.w - SLIDER_VALUE_WIDTH,
                             rect.y + (rect.h - self.fonts.field:getHeight()) / 2, SLIDER_VALUE_WIDTH, "right")
    else
        local is_focused = self.focus == i
        local is_bad = read_number(row) == nil

        love.graphics.setColor(is_focused and FIELD_FOCUS_COLOR or FIELD_COLOR)
        love.graphics.rectangle("fill", rect.x, rect.y, rect.w, rect.h)
        love.graphics.setColor(is_bad and BAD_COLOR or FIELD_BORDER_COLOR)
        love.graphics.rectangle("line", rect.x, rect.y, rect.w, rect.h)

        -- the caret blinks, and is hidden while the next keystroke would replace the whole text
        local blink_on = love.timer.getTime() % CARET_PERIOD < CARET_PERIOD / 2
        local caret_visible = is_focused and not self.fresh and blink_on
        local text_y = rect.y + rect.h / 2 - self.fonts.field:getHeight() / 2

        love.graphics.setColor(is_bad and BAD_COLOR or {1, 1, 1})
        love.graphics.printf(row.text .. (caret_visible and "|" or ""), rect.x + 6, text_y, rect.w - 12,
                             "right")
    end
end

-- Draws the visible rows, clipped to the form's area, and a thin scroll bar when the rows do not fit.
function form.draw(self)
    local area = self.area
    love.graphics.setScissor(area.x, area.y, area.w, area.h)

    for i, row in ipairs(self.rows) do
        local rect = get_control_rect(self, i)
        local row_y = rect.y - CONTROL_PADDING

        if row_y + ROW_HEIGHT >= area.y and row_y <= area.y + area.h then
            local text_y = row_y + ROW_HEIGHT / 2 - self.fonts.label:getHeight() / 2
            love.graphics.setFont(self.fonts.label)

            if row.kind == "header" then
                -- section titles sit a little lower, closer to the rows they introduce
                love.graphics.setColor(HEADER_COLOR)
                love.graphics.printf(row.label, area.x, text_y + 6, area.w, "left")
            elseif row.kind == "warning" then
                if row.is_shown(self) then
                    love.graphics.setColor(BAD_COLOR)
                    love.graphics.printf(row.label, area.x, text_y, area.w, "left")
                end
            else
                love.graphics.setColor(1, 1, 1, 1)
                love.graphics.printf(row.label, area.x, text_y, area.w - rect.w - 12, "left")
                draw_control(self, i, row, rect)
            end
        end
    end

    local content = get_content_height(self)
    if content > area.h then
        local bar_height = area.h * area.h / content
        local bar_y = area.y + (area.h - bar_height) * self.scroll / (content - area.h)

        love.graphics.setColor(1, 1, 1, 0.3)
        love.graphics.rectangle("fill", area.x + area.w + 6, bar_y, 4, bar_height)
    end

    love.graphics.setScissor()
    love.graphics.setColor(1, 1, 1, 1)
end

-- Height of one row in pixels (for the scenes that size the form to its rows).
form.ROW_HEIGHT = ROW_HEIGHT

return form
