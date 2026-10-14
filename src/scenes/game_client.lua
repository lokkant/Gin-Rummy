-- The main game scene (client): owns the shared `state` table and wires the client/* modules together -
-- network messages (messages), mouse input (input), layout, HUD and overlays. load(ip, options) connects
-- to the server at once; when the player hosts, the server runs in this process (see start_menu.lua). It
-- implements the scene API of SceneManager (load, resize, mouse/key callbacks, update, draw).

require 'animations'

local love = require "love"
local network = require "network"
local server = require "server"
local layout = require "client/layout"
local knock = require "client/knock"
local hud = require "client/hud"
local overlays = require "client/overlays"
local input = require "client/input"
local messages = require "client/messages"
local sounds = require "client/sounds"
local ambience = require "client/horror/ambience"
local hum = require "client/standard/hum"
local settings_panel = require "client/settings_panel"
local ai_session = require "ai/session"

local Scene = {}

-- The shared game state, created by Scene.load.
local state

-- Closes the connection and goes back: a host also shuts its server down and returns to the start menu,
-- a joining player returns to the address menu.
local function leave_to_menu()
    network.close()
    ambience.stop_ambient()
    hum.stop()
    settings_panel.close()

    -- the wipe takes a while and the scene is still updated meanwhile: no sound may start again
    if state ~= nil then state.is_leaving = true end

    if state ~= nil and state.hosting then
        ai_session.stop()
        server.stop()
        SceneManager.switch("start")
    else
        SceneManager.switch("menu")
    end
end

-- Creates the state table that all client/* modules read and write:
--   server_address, leave_to_menu   used by the connection overlays and for leaving
--   hosting, host_addresses         we run the server: the addresses the other player can join with
--   animations                      Animations() scheduler: flying cards, pauses, waiting for the wipe
--   pending_messages                server messages waiting for messages.process_next
--   has_started_first_game          true once the first "new_game" was handled
--   is_my_turn                      we may act now (draw, then discard or knock)
--   is_game_over, game_over_info    the match ended / the game_over message
--   is_paused                       the pause menu is open (ESC)
--   is_leaving                      the scene is being left (the wipe is running): no new sounds
--   round_result                    the round_result message while its banner is shown
--   my_total_score, opponent_total_score   totals shown by the HUD
--   rematch_response_sent, opponent_left   state of the rematch question
--   dragging_card, drag_offset_x/y  the card being dragged and where it was grabbed
--   pressed_card                    the hand card the mouse is held on and has not moved away from yet: a
--                                   click when released, a drag (dragging_card) once the mouse moves
--   hovered_card                    the hand card under the cursor (it is enlarged)
--   selected_card                   the hand card picked with a click: it stays lifted and is what a click
--                                   on the discard pile or on KNOCK throws away; it is forgotten when the
--                                   hand changes (selected_revision: the hand's revision when it was picked)
--   taken_from_discard              card taken from the discard pile this turn (can't be thrown back)
--   draw_requested                  a stock draw was sent and its answer is pending
--   deal_cards_left, is_deal_pause_due   cards of the deal still to come, and whether the opponent's first
--                                   move must wait for the deal to settle (see messages.process_next)
--   waiting_for_layoff              the layoff scene is about to run (or runs): the network messages that
--                                   come after "layoff_phase" stay in the inbox for it and for this scene's
--                                   return
--   turn_timer                      {elapsed, limits} how long our turn has gone without a game step, and the
--                                   server's limits (nil when it sent none); see client/impatience.lua
-- layout.create adds deck, discard_pile, player_hand, opponent_hand, opponent_card_reference and layout.
local function new_state(address, options)
    return {
        server_address = address,
        leave_to_menu = leave_to_menu,
        hosting = options.hosting == true,
        host_addresses = options.addresses or {},
        animations = Animations(),

        pending_messages = {},
        has_started_first_game = false,

        is_my_turn = false,
        is_game_over = false,
        is_paused = false,
        round_result = nil,
        game_over_info = nil,
        my_total_score = 0,
        opponent_total_score = 0,
        rematch_response_sent = false,
        opponent_left = false,

        dragging_card = nil,
        pressed_card = nil,
        drag_offset_x = 0,
        drag_offset_y = 0,
        hovered_card = nil,
        selected_card = nil,
        selected_revision = 0,
        taken_from_discard = nil,
        draw_requested = false,
        deal_cards_left = 0,
        is_deal_pause_due = false,
        waiting_for_layoff = false,
        turn_timer = nil
    }
end

-- Scene entry (SceneManager.switch("game", ip, options)): connects to the server, creates a fresh state and
-- builds the table. options (optional): hosting = true when the server runs in this process, addresses =
-- the list of "ip:port" strings to show the other player. The connection result is shown by the overlays
-- while the status is "connecting".
function Scene.load(ip, options)
    options = options or {}

    network.connect(ip)

    state = new_state(ip, options)

    hud.load(state)
    layout.create(state)
end

-- Re-lays out the table after a window resize (ignored before the table exists).
function Scene.resize(w, h)
    if state == nil or state.deck == nil then return end

    layout.apply(state, w, h)
end

-- What each action name returned by overlays.handle_click does.
local overlay_actions = {
    leave = leave_to_menu,
    rematch_no = leave_to_menu,
    rematch_yes = function()
        state.rematch_response_sent = true
        network.send({type = "rematch_response", answer = true})
    end,
    open_settings = settings_panel.open
}

-- The settings screen (opened from the pause menu) gets the click first, then the overlays; only when none
-- consumed it does it reach the table.
function Scene.mousepressed(x, y, button)
    if settings_panel.mousepressed(x, y, button) then return end

    local consumed, action = overlays.handle_click(state, x, y, button)

    if consumed then
        if action then
            sounds.play_click()
            overlay_actions[action]()
        end
        return
    end

    input.mousepressed(state, x, y, button)
end

-- Ignored while paused (pausing drops a dragged card, see keypressed), except by the settings screen.
function Scene.mousereleased(x, y, button)
    settings_panel.mousereleased(x, y, button)

    if state.is_paused then return end

    input.mousereleased(state, x, y, button)
end

-- Mouse moves drag the held card; ignored while paused, except by the settings screen (a slider).
function Scene.mousemoved(x, y)
    settings_panel.mousemoved(x, y)

    if state.is_paused then return end

    input.mousemoved(state, x, y)
end

-- The mouse wheel scrolls the settings screen.
function Scene.wheelmoved(dx, dy)
    settings_panel.wheelmoved(dy)
end

-- ESC closes the settings screen if it is open, else toggles the pause menu (not after the game is over);
-- pausing drops a card that is being dragged or pressed.
-- Other keys are the keyboard controls of the table (see input.keypressed) unless an overlay covers it.
function Scene.keypressed(key)
    if settings_panel.keypressed(key) then return end

    if key == "escape" then
        if not state.is_game_over then
            state.is_paused = not state.is_paused

            if state.is_paused then
                state.dragging_card = nil
                state.pressed_card = nil
            end
        end
    elseif not overlays.covers_table(state) then
        input.keypressed(state, key)
    end
end

-- Another scene replaces this one (after the wipe): the sounds of the table (the heart, the hum of the lamp,
-- the faint hum) stop at once, since nothing updates them any more.
function Scene.leave()
    ambience.stop_heartbeat()
    ambience.stop_ambient()
    hum.stop()
end

-- The layoff scene is over and this scene is on screen again (see SceneManager.set): the network messages
-- that were held back for it (the result of the round and the new deal) are taken in again.
function Scene.resume()
    state.waiting_for_layoff = false
end

-- Per frame: move the cards, advance the animations, handle at most one queued server message (it may start
-- new animations), update the hover, and read new network packets last.
function Scene.update(dt)
    local mx, my = love.mouse.getPosition()

    -- under an overlay the cursor is "nowhere", so the cards, deck and pile lose their hover
    if overlays.covers_table(state) then
        mx, my = -1, -1
    end

    state.player_hand:update(dt, layout.get_card_speed(), state.dragging_card, state.hovered_card,
                             state.selected_card, layout.get_card_return_speed())
    state.opponent_hand:update(dt, layout.get_card_speed(), state.dragging_card, state.hovered_card)
    state.deck:update(dt, mx, my)
    state.deck:set_count(state.stock_count)
    state.discard_pile:update(dt, mx, my)

    state.animations:update(dt)
    hud.update(state, dt)

    messages.process_next(state)

    input.update_hover(state, mx, my)

    messages.receive(state)
end

-- Draw order, back to front: table (with the spotlight), the watchers, stock, discard pile, eye, our hand,
-- flying cards, opponent's hand, KNOCK button, scores, the card being dragged, cracked glass, overlays.
function Scene.draw()
    hud.draw_background(state)
    hud.draw_watchers(state)

    state.deck:draw()
    state.discard_pile:draw()
    hud.draw_centerpiece(state)
    state.opponent_hand:draw()

    state.player_hand:draw(state.dragging_card, state.hovered_card, state.selected_card)
    state.animations:draw()

    hud.draw_knock_button(state)
    hud.draw_arrange_button(state)
    hud.draw_scores(state)
    state.player_hand:draw_dragged(state.dragging_card)
    hud.draw_cracks(state)

    overlays.draw(state)

    love.graphics.setColor(1, 1, 1, 1)
end

return Scene
