-- The first screen (client): the player chooses to play against the computer (PLAY VS COMPUTER with a
-- strength button; a server for this computer only and the computer player start at once), to join
-- somebody's game ("menu", scenes/connect_menu.lua), to host one ("host", scenes/host_setup.lua: port,
-- settings, then the game server starts inside this program and the player enters the room as a normal
-- player) or to change their own settings (the screen of client/settings_panel.lua, drawn over this menu).

local love = require "love"
local config = require "config"
local server = require "server"
local server_config = require "server_config"
local ai_session = require "ai/session"
local ui = require "ui"
local felt = require "client/felt"
local settings_panel = require "client/settings_panel"
local sounds = require "client/sounds"

local Scene = {}

local BUTTON_WIDTH = 360
local BUTTON_HEIGHT = 60
local LEVEL_BUTTON_WIDTH = 210
local BUTTON_GAP = 14
local ROW_SPACING = 80

-- The ports tried for a game against the computer (the first free one is used).
local FIRST_PORT = 6789
local LAST_PORT = 6799

local GREEN = {0.3, 0.6, 0.3, 1}
local BLUE = {0.25, 0.4, 0.65, 1}
local GRAY = {0.3, 0.3, 0.3, 1}
local DARK_RED = {0.6, 0.2, 0.2, 1}

local title_font
local font
local label_font

-- The message under the buttons (nil when there is none).
local error_message

-- Returns the rectangles of the buttons for the current window size. The block is centred; the strength
-- button sits right of PLAY VS COMPUTER.
local function get_layout()
    local w, h = love.graphics.getWidth(), love.graphics.getHeight()
    local top = h / 2 - ROW_SPACING * 1.8
    local x = w / 2 - BUTTON_WIDTH / 2

    return {
        play = {x = x, y = top, w = BUTTON_WIDTH, h = BUTTON_HEIGHT},
        level = {x = x + BUTTON_WIDTH + BUTTON_GAP, y = top, w = LEVEL_BUTTON_WIDTH, h = BUTTON_HEIGHT},
        join = {x = x, y = top + ROW_SPACING, w = BUTTON_WIDTH, h = BUTTON_HEIGHT},
        host = {x = x, y = top + ROW_SPACING * 2, w = BUTTON_WIDTH, h = BUTTON_HEIGHT},
        settings = {x = x, y = top + ROW_SPACING * 3, w = BUTTON_WIDTH, h = BUTTON_HEIGHT},
        quit = {x = x, y = top + ROW_SPACING * 4.2, w = BUTTON_WIDTH, h = BUTTON_HEIGHT}
    }
end

-- Scene entry: fonts are made once; the settings of an earlier hosted game are put back and the old message
-- goes away.
function Scene.load()
    sounds.load()
    server_config.reset()
    error_message = nil
    settings_panel.close()

    if font == nil then
        title_font = love.graphics.newFont("ArchivoBlack-Regular.ttf", 64)
        font = love.graphics.newFont("ArchivoBlack-Regular.ttf", 24)
        label_font = love.graphics.newFont("ArchivoBlack-Regular.ttf", 18)
    end
end

-- Starts a game against the computer: a server that only this computer can reach (the first free port of
-- FIRST_PORT..LAST_PORT), the computer player of the chosen strength seated at it, and the game scene as the
-- host. A problem stays on this screen as a message.
local function play_against_computer()
    error_message = nil

    local port
    for candidate = FIRST_PORT, LAST_PORT do
        if server.start(candidate, "127.0.0.1") then
            port = candidate
            break
        end
    end

    if port == nil then
        error_message = "No free port for the game (" .. FIRST_PORT .. "-" .. LAST_PORT .. ")"
        return
    end

    local started, problem = ai_session.start(ai_session.level_name(config.ai_level))
    if not started then
        server.stop()
        error_message = "Can't start the computer player: " .. tostring(problem)
        return
    end

    SceneManager.switch("game", "127.0.0.1:" .. port, {hosting = true, addresses = {}})
end

-- Returns the label of the strength button: "LEVEL: MEDIUM".
local function get_level_label()
    return "LEVEL: " .. string.upper(ai_session.level_name(config.ai_level))
end

-- The buttons: play against the computer, its strength (one click moves to the next, from strong back to
-- simple), join (to the address screen), host (to the host screen), settings, quit.
function Scene.mousepressed(x, y, button)
    if settings_panel.mousepressed(x, y, button) then return end
    if button ~= 1 then return end

    local rects = get_layout()

    for _, name in ipairs({"play", "level", "join", "host", "settings", "quit"}) do
        if ui.point_in_rect(x, y, rects[name]) then
            sounds.play_click()
            break
        end
    end

    if ui.point_in_rect(x, y, rects.play) then
        play_against_computer()
    elseif ui.point_in_rect(x, y, rects.level) then
        config.ai_level = config.ai_level % #ai_session.LEVELS + 1
    elseif ui.point_in_rect(x, y, rects.join) then
        SceneManager.switch("menu")
    elseif ui.point_in_rect(x, y, rects.host) then
        SceneManager.switch("host")
    elseif ui.point_in_rect(x, y, rects.settings) then
        settings_panel.open()
    elseif ui.point_in_rect(x, y, rects.quit) then
        -- the wipe plays first, the program closes when the screen is covered
        SceneManager.flash(love.event.quit)
    end
end

-- A slider of the settings screen follows the mouse.
function Scene.mousemoved(x, y)
    settings_panel.mousemoved(x, y)
end

-- Letting go of a slider of the settings screen saves it.
function Scene.mousereleased(x, y, button)
    settings_panel.mousereleased(x, y, button)
end

-- The mouse wheel scrolls the settings screen.
function Scene.wheelmoved(dx, dy)
    settings_panel.wheelmoved(dy)
end

-- ESC closes the settings screen.
function Scene.keypressed(key)
    settings_panel.keypressed(key)
end

-- Draws the title, the buttons and the message, if any.
function Scene.draw()
    local w, h = love.graphics.getWidth(), love.graphics.getHeight()
    local rects = get_layout()

    felt.draw_plain()

    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setFont(title_font)
    love.graphics.printf("GIN RUMMY", 0, rects.play.y - 100, w, "center")

    love.graphics.setFont(font)
    ui.draw_button(rects.play, "PLAY VS COMPUTER", GREEN)
    ui.draw_button(rects.join, "JOIN A GAME", BLUE)
    ui.draw_button(rects.host, "HOST A GAME", BLUE)
    ui.draw_button(rects.settings, "SETTINGS", GRAY)
    ui.draw_button(rects.quit, "QUIT", DARK_RED)

    love.graphics.setFont(label_font)
    ui.draw_button(rects.level, get_level_label(), GRAY)

    if error_message ~= nil then
        love.graphics.setColor(0.9, 0.3, 0.3)
        love.graphics.printf(error_message, 0, rects.quit.y + rects.quit.h + 20, w, "center")
    end

    love.graphics.setColor(1, 1, 1)
    settings_panel.draw()
end

return Scene
