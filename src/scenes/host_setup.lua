-- The "Host a game" screen (client): the host picks the port, sets with sliders how many seconds each phase
-- of a turn lasts and decides whether more people may join as spectators (and what they see). START SERVER
-- then starts the game server inside this program with those settings and enters the room as a normal
-- player; the game scene shows the address the other player must use. The atmosphere (horror, standard or
-- unicorn) is not the host's business: every player picks their own in the settings; the labels here say
-- nothing of any one atmosphere.

local love = require "love"
local config = require "config"
local server = require "server"
local host_info = require "host_info"
local server_config = require "server_config"
local ui = require "ui"
local form = require "client/form"
local sounds = require "client/sounds"
local felt = require "client/felt"

local Scene = {}

local DEFAULT_PORT = 6789

local FORM_WIDTH = 640
local BUTTON_WIDTH = 260
local BUTTON_HEIGHT = 50

local GREEN = {0.3, 0.6, 0.3, 1}
local GRAY = {0.3, 0.3, 0.3, 1}

-- The settings of the form, in the order they are shown: the key of config.lua, the label and the range of
-- the slider in seconds. No time can be set above MAX_TIME seconds here; a host's own value above that (from
-- user_config.lua) is shown at the end of the slider and becomes MAX_TIME when the server is started.
local MAX_TIME = 30
local TIMES = {
    {key = "idle_warning_start", label = "Tension starts to grow after (s)", min = 1, max = MAX_TIME},
    {key = "idle_warning_full_delay", label = "Glass cracks after another (s)", min = 1,
     max = MAX_TIME},
    {key = "idle_loss_delay", label = "Round is lost after the crack (s)", min = 0, max = MAX_TIME}
}

-- The rows of the spectators section (see client/form.lua): a check box "allow spectators" and a choice of
-- what they see; the choice is used only while the check box is on, and a warning shows when they would see
-- all the cards (a spectator could tell a player the cards of the opponent).
local SPECTATOR_WARNING_FIRST = "Warning: a spectator who sees all cards"
local SPECTATOR_WARNING_SECOND = "can tell them to a player (cheating)"

local title_font
local label_font
local field_font
local hint_font

local settings_form
-- The message under the buttons and the typed port, which is kept between visits.
local message
local port_text = tostring(DEFAULT_PORT)

-- Builds the rows of the form: the port, a slider for each of TIMES at the host's own value and the
-- spectator settings.
local function build_rows()
    local rows = {
        {kind = "number", key = "port", label = "Port", text = port_text, min = 1, max = 65535,
         integer = true},
        {kind = "header", label = "Time for each phase of a turn"}
    }

    for _, time in ipairs(TIMES) do
        local value = math.max(time.min, math.min(time.max, config[time.key]))

        table.insert(rows, {kind = "slider", key = time.key, label = time.label, value = value,
                            min = time.min, max = time.max, integer = true, unit = " s"})
    end

    -- Returns true while spectators are allowed and would see all the cards.
    local function is_cheating_possible(self)
        return form.get_value(self, "allow_spectators") == true and
               form.get_value(self, "spectators_see_all") == true
    end

    table.insert(rows, {kind = "header", label = "Spectators"})
    table.insert(rows, {kind = "checkbox", key = "allow_spectators", label = "Allow spectators",
                        value = config.allow_spectators == true})
    table.insert(rows, {kind = "choice", key = "spectators_see_all", label = "Spectators see",
                        enabled_by = "allow_spectators", index = config.spectators_see_all and 2 or 1,
                        choices = {{value = false, text = "TABLE ONLY"}, {value = true, text = "ALL CARDS"}}})
    table.insert(rows, {kind = "warning", label = SPECTATOR_WARNING_FIRST, is_shown = is_cheating_possible})
    table.insert(rows, {kind = "warning", label = SPECTATOR_WARNING_SECOND, is_shown = is_cheating_possible})

    return rows
end

-- Returns the rectangles of the form and of the START SERVER and BACK buttons.
local function get_layout()
    local w, h = love.graphics.getWidth(), love.graphics.getHeight()
    local form_height = #settings_form.rows * form.ROW_HEIGHT
    local top = math.max(90, h / 2 - (form_height + BUTTON_HEIGHT + 14) / 2 - 20)
    local buttons_y = top + form_height + 20

    return {
        form = {x = w / 2 - FORM_WIDTH / 2, y = top, w = FORM_WIDTH, h = form_height},
        start = {x = w / 2 - BUTTON_WIDTH - 7, y = buttons_y, w = BUTTON_WIDTH, h = BUTTON_HEIGHT},
        back = {x = w / 2 + 7, y = buttons_y, w = BUTTON_WIDTH, h = BUTTON_HEIGHT}
    }
end

-- Scene entry: fonts are made once, the settings of an earlier game are put back and the form is built.
function Scene.load()
    love.keyboard.setTextInput(true)
    server_config.reset()

    if field_font == nil then
        title_font = love.graphics.newFont("ArchivoBlack-Regular.ttf", 48)
        label_font = love.graphics.newFont("ArchivoBlack-Regular.ttf", 18)
        field_font = love.graphics.newFont("ArchivoBlack-Regular.ttf", 20)
        hint_font = love.graphics.newFont("ArchivoBlack-Regular.ttf", 15)
    end

    message = nil
    settings_form = form.new(build_rows(), {label = label_font, field = field_font})
    form.set_area(settings_form, get_layout().form)
end

-- Re-lays the form out after the window changed size.
function Scene.resize()
    form.set_area(settings_form, get_layout().form)
end

-- Applies the chosen times and starts the server on the typed port, then enters the room. A bad port, or
-- one that can't be used, stays on this screen as a message.
local function start_server()
    local values, problem = form.read_values(settings_form)

    if values == nil then
        message = problem
        return
    end

    port_text = tostring(values.port)

    local times = {}
    for _, time in ipairs(TIMES) do
        times[time.key] = values[time.key]
    end
    times.allow_spectators = values.allow_spectators
    times.spectators_see_all = values.spectators_see_all

    server_config.reset()
    server_config.apply(times)

    local started, start_problem = server.start(values.port)

    if not started then
        server_config.reset()
        message = start_problem
        return
    end

    SceneManager.switch("game", "127.0.0.1:" .. values.port, {
        hosting = true,
        addresses = host_info.get_addresses(values.port)
    })
end

-- Typed text goes to the focused field.
function Scene.textinput(t)
    form.textinput(settings_form, t)
end

-- Escape goes back; Enter on a field moves on, and starts the server when no field has the focus.
function Scene.keypressed(key)
    if key == "escape" then
        SceneManager.switch("start")
    elseif form.keypressed(settings_form, key) then
        return
    elseif key == "return" or key == "kpenter" then
        start_server()
    end
end

-- The mouse wheel scrolls the form (it only moves when the window is too small for all rows).
function Scene.wheelmoved(dx, dy)
    form.wheelmoved(settings_form, dy)
end

-- A dragged slider follows the mouse.
function Scene.mousemoved(x, y)
    form.mousemoved(settings_form, x, y)
end

-- Letting go of the button ends the drag of a slider.
function Scene.mousereleased(x, y, button)
    form.mousereleased(settings_form, x, y, button)
end

-- The form takes the clicks on its rows; the two buttons start the server or go back.
function Scene.mousepressed(x, y, button)
    if form.mousepressed(settings_form, x, y, button) or button ~= 1 then return end

    local rects = get_layout()

    if ui.point_in_rect(x, y, rects.start) then
        sounds.play_click()
        start_server()
    elseif ui.point_in_rect(x, y, rects.back) then
        sounds.play_click()
        SceneManager.switch("start")
    end
end

-- Draws the table, the title, the form, the buttons and the message.
function Scene.draw()
    local w = love.graphics.getWidth()
    local rects = get_layout()

    felt.draw_plain()

    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setFont(title_font)
    love.graphics.printf("HOST A GAME", 0, math.max(10, rects.form.y - 75), w, "center")

    form.draw(settings_form)

    love.graphics.setFont(label_font)
    ui.draw_button(rects.start, "START SERVER", GREEN)
    ui.draw_button(rects.back, "BACK", GRAY)

    if message then
        love.graphics.setFont(hint_font)
        love.graphics.setColor(0.9, 0.3, 0.3)
        love.graphics.printf(message, w * 0.15, rects.back.y + rects.back.h + 16, w * 0.7, "center")
    end

    love.graphics.setColor(1, 1, 1, 1)
end

return Scene
