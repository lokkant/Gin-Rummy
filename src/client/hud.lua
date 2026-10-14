-- Heads-up display of the game scene: the table with the spotlight on the active player's half (and the
-- pale watchers in the dark half), the eye that watches the cursor in our turn, the KNOCK button with the
-- deadwood counter, and the scores. Also drives the unsettling effects that depend on the turn: the
-- nervousness of the cards, the eye peeking in the opponent's turn and the sounds that belong to them.
-- Owns the fonts (loaded once) and the 1x1 white image the spotlight shader is drawn on. Called from
-- scenes/game_client.lua; reads the shared game state.

require 'shaders'

local love = require "love"
local ui = require "ui"
local knock = require "client/knock"
local messages = require "client/messages"
local eye = require "client/horror/eye"
local impatience = require "client/impatience"
local sounds = require "client/sounds"
local watchers = require "client/horror/watchers"
local ambience = require "client/horror/ambience"
local lamp = require "client/standard/lamp"
local unicorn = require "client/unicorn/unicorn"
local neigh = require "client/unicorn/neigh"
local atmosphere = require "client/atmosphere"
local hum = require "client/standard/hum"
local felt = require "client/felt"
local horror = require "client/horror"
local config = require "config"
local horror_config = require "client/horror/config"

local hud = {}

-- How fast the opponent's fan spreads and closes again (per second, like LIGHT_SPEED). Slow on purpose: the
-- cards drift apart and back instead of snapping.
local RESTLESS_SPEED = 1.2
-- How much more the opponent's cards sway at full restlessness (1 = twice as much as usual).
local RESTLESS_SWAY_EXTRA = 1
-- How fast the light follows the turn (per second; the remaining distance shrinks by this factor).
local LIGHT_SPEED = 6

-- RGBA of the KNOCK button when a knock is possible / impossible.
local KNOCK_AVAILABLE_COLOR = {0.8, 0.2, 0.2, 1}
local KNOCK_UNAVAILABLE_COLOR = {0.4, 0.4, 0.4, 0.6}
-- RGBA of the meld arrangement button when there are several arrangements / only one.
local ARRANGE_AVAILABLE_COLOR = {0.25, 0.4, 0.65, 1}
local ARRANGE_UNAVAILABLE_COLOR = {0.4, 0.4, 0.4, 0.6}

-- Shared resources, created once by hud.load.
local fonts

-- Loads the fonts (once) and exposes them as state.fonts; also creates the light's own state:
-- spotlight.turn is 0 with the light on the opponent and 1 on us, spotlight.open is 0 while one player is
-- to move and 1 when nobody is (before the match, round result, end of the match): then the cards of both
-- players are open and both are lit.
function hud.load(state)
    if fonts == nil then
        fonts = {
            base = love.graphics.newFont("ArchivoBlack-Regular.ttf"),
            number = love.graphics.newFont("ArchivoBlack-Regular.ttf", 28),
            small = love.graphics.newFont("ArchivoBlack-Regular.ttf", 18),
            gin = love.graphics.newFont("ArchivoBlack-Regular.ttf", 48),
            round_result = love.graphics.newFont("ArchivoBlack-Regular.ttf", 20)
        }
    end

    state.fonts = fonts
    state.spotlight = {turn = 0.5, open = 1}
    state.eye = eye.create()
    state.lamp = lamp.create()
    state.unicorn = unicorn.create()
    state.impatience = impatience.create()
    state.watchers = watchers.create()
    -- stock_count: the cards left in the stock (the server does not send it: the messages that take a card
    -- out of the stock count it down, see messages.lua);
    -- opponent_idle: seconds the opponent has taken for their move so far (the server's clock of their turn,
    -- 0 outside it); opponent_limits: the limits of that clock, nil while it does not run (see messages.lua);
    -- eye_peek: seconds until the eye's next peek in the opponent's turn (nil = not drawn yet) and seconds
    -- the current peek still lasts.
    state.stock_count = messages.STOCK_SIZE
    state.opponent_idle = 0
    state.opponent_limits = nil
    state.eye_peek = {wait = nil, remaining = 0}
    sounds.load()
    ambience.load()
    hum.load()
    neigh.load()
end

-- Whose turn the light shows: "me", "opponent" or nil when nobody's (before the match, while a round
-- result or the end screen is up).
local function get_active_side(state)
    if not state.has_started_first_game or state.is_game_over or state.round_result ~= nil then
        return nil
    end

    return state.is_my_turn and "me" or "opponent"
end

-- How worried the opponent is, 0..1: it grows from 0 to 1 between the first and the second limit of their
-- turn timer (the server's limits, sent with "opponent_turn_started"), like our own stress does for us, and
-- stays at 1 after that. It is 0 while their clock is not running.
local function get_opponent_stress(state)
    local limits = state.opponent_limits
    if limits == nil then return 0 end

    local span = math.max(0.001, limits.fade_full - limits.fade_start)

    return math.max(0, math.min(1, (state.opponent_idle - limits.fade_start) / span))
end

-- Per frame in the opponent's turn: returns the openness the eye peeks with, or nil while it stays shut.
-- After a random wait (horror_config.eye_peek_interval_min.._max, counted in the opponent's turns only) it
-- opens a slit for horror_config.eye_peek_duration seconds.
local function update_eye_peek(state, dt, is_opponents_turn)
    local peek = state.eye_peek

    if not is_opponents_turn or not horror.is_on("eye_peek_enabled") then
        peek.remaining = 0
        return nil
    end

    if peek.remaining > 0 then
        peek.remaining = peek.remaining - dt
        return horror_config.eye_peek_openness
    end

    if peek.wait == nil then
        peek.wait = horror_config.eye_peek_interval_min +
                    love.math.random() * (horror_config.eye_peek_interval_max - horror_config.eye_peek_interval_min)
    end

    peek.wait = peek.wait - dt
    if peek.wait <= 0 then
        peek.wait = nil
        peek.remaining = horror_config.eye_peek_duration
        return horror_config.eye_peek_openness
    end

    return nil
end

-- Per frame (dt in seconds). Moves the light towards the active player and fades it out when nobody is
-- active; wakes the eye in our turn (it follows the cursor) and lets it sleep in the opponent's turn
-- except for a rare short peek; counts how long the opponent has been thinking; runs our own turn timer (a
-- taking-too-long player gets a red eye and a cracked screen); updates the nervousness of the hands, the
-- watchers and the sounds.
function hud.update(state, dt)
    local spotlight = state.spotlight
    local side = get_active_side(state)
    local follow = math.min(1, dt * LIGHT_SPEED)

    if side ~= nil then
        local target = side == "me" and 1 or 0
        spotlight.turn = spotlight.turn + (target - spotlight.turn) * follow
    end

    spotlight.open = spotlight.open + ((side == nil and 1 or 0) - spotlight.open) * follow

    if side == "opponent" and state.opponent_limits ~= nil then
        state.opponent_idle = state.opponent_idle + dt
    else
        state.opponent_idle = 0
    end
    local opponent_stress = get_opponent_stress(state)

    if impatience.update(state.impatience, dt, state.turn_timer, state.is_my_turn) then
        ambience.stop_heartbeat()
        hum.stop()
        sounds.play_crack()
    end

    -- The heart beats (horror mode) or the lamp hums (standard mode) from the moment the stress starts to
    -- grow until the glass cracks; the hum gets louder with the stress. None of it starts again while the
    -- scene is being left (the wipe runs, the scene is still updated).
    local is_leaving = state.is_leaving == true
    local is_beating = state.impatience.crack == nil and not is_leaving
    ambience.update_heartbeat(dt, state.impatience.stress, is_beating)
    hum.update(dt, state.impatience.stress, is_beating)
    neigh.update(state.impatience.stress, is_beating)
    ambience.update_opponent_heartbeat(dt, opponent_stress, side == "opponent" and not is_leaving)

    -- Faint hum that comes and goes (it fades away while we hesitate), and the rare rustle and knock from
    -- the dark side, which only come when nothing happens on the table.
    local is_quiet = state.has_started_first_game and not state.is_game_over and side ~= nil and
                     not state.animations:is_busy() and not state.animations:is_active("discard_pile")
    if not is_leaving then
        ambience.update_ambient(dt, state.impatience.stress, state.is_my_turn)
        ambience.update_phantom(dt, is_quiet)
        ambience.update_knock(dt, is_quiet)
    end
    sounds.update(dt)
    state.eye.stress = state.impatience.stress

    -- The eye (horror mode) follows the cursor in our turn; in the opponent's turn it sleeps, except for a
    -- rare short peek (a slit, looking up at their cards). The lamp (standard mode) burns in our turn. The
    -- unicorn (unicorn mode) does its scenes, and watches an hourglass run out while we take too long and the
    -- glass has not cracked yet (the worry is our stress).
    local is_awake = side == "me"
    local peek_openness = update_eye_peek(state, dt, side == "opponent")

    local center = state.layout.eye_center
    local mouse_x, mouse_y = love.mouse.getPosition()
    eye.update(state.eye, dt, is_awake, mouse_x, mouse_y, center.x, center.y, eye.get_pixel_size(),
               peek_openness)
    lamp.update(state.lamp, dt, is_awake, state.impatience.stress, side == "opponent")
    local worry = (state.is_my_turn and state.impatience.crack == nil) and state.impatience.stress or 0
    unicorn.update(state.unicorn, dt, is_awake, worry)

    -- Cards sway more; our own stress adds to it, and the opponent's hand gets restless while they take
    -- long: the cards twitch more and the fan spreads.
    local nervousness = horror.multiplier("card_nervousness")
    if state.player_hand then
        state.player_hand.nervousness = nervousness * (1 + state.impatience.stress)
    end
    if state.opponent_hand then
        local restlessness = horror.is_on("opponent_restlessness") and opponent_stress or 0
        local current = state.opponent_hand.restlessness
        current = current + (restlessness - current) * math.min(1, dt * RESTLESS_SPEED)
        state.opponent_hand.restlessness = current

        -- the sway follows the smoothed value, so it never jumps when the opponent moves
        state.opponent_hand.nervousness = nervousness * (1 + RESTLESS_SWAY_EXTRA * current)
    end

    watchers.update(state.watchers, dt, state)
end

-- Draws the pale eyes that watch from the dark half of the table; they lie on the felt, under the cards.
function hud.draw_watchers(state)
    watchers.draw(state.watchers)
end

-- Draws the cracked glass (if any) over the table; its cracks start at the eye (or the lamp).
function hud.draw_cracks(state)
    local center = state.layout.eye_center
    impatience.draw(state.impatience, center.x, center.y)
end

-- Draws the centrepiece of the table, to the right of its centre: the eye in the horror atmosphere, the lamp
-- in the standard one, the unicorn in the unicorn one.
function hud.draw_centerpiece(state)
    local center = state.layout.eye_center
    local mode = atmosphere.get()

    if mode == "horror" then
        eye.draw(state.eye, center.x, center.y, eye.get_pixel_size())
    elseif mode == "unicorn" then
        unicorn.draw(state.unicorn, center.x, center.y, unicorn.get_pixel_size())
    else
        lamp.draw(state.lamp, center.x, center.y, lamp.get_pixel_size())
    end
end

-- Paints the table. While a player is to move the light is over their row (the two rows' lights fade into
-- each other with the turn); when nobody is, both rows and the middle are lit. The rest stays dark, so
-- there is always a vignette.
function hud.draw_background(state)
    local spotlight = state.spotlight
    local top_level = math.max(spotlight.open, 1 - spotlight.turn)
    local bottom_level = math.max(spotlight.open, spotlight.turn)

    -- the more the table is lit all over, the smaller the lights (felt.OPEN_SPREAD), so the corners stay dark
    local spread = 1 - (1 - felt.OPEN_SPREAD) * spotlight.open

    felt.draw({{0.5, felt.LIGHT_Y_OPPONENT, top_level}, {0.5, felt.LIGHT_Y_PLAYER, bottom_level},
               {0.5, 0.5, spotlight.open}}, spread)
end

-- Draws the KNOCK button (red when knocking is possible right now, grey otherwise) and the deadwood count
-- above it. knock.evaluate gives the card the knock would discard (nil if not possible) and the number
-- shown.
function hud.draw_knock_button(state)
    local button = state.layout.knock_button
    local discard_card, deadwood = knock.evaluate(state)
    local is_available = state.is_my_turn and not state.is_game_over and discard_card ~= nil

    love.graphics.setFont(state.fonts.base)
    ui.draw_button(button, "KNOCK", is_available and KNOCK_AVAILABLE_COLOR or KNOCK_UNAVAILABLE_COLOR)

    love.graphics.printf("Deadwood: " .. tostring(deadwood), button.x, button.y - 24, button.w, "center")
end

-- Draws the button under KNOCK that shows the next meld arrangement of the hand ("MELDS 1/2": the shown
-- arrangement of the equally good ones); grey when there is only one.
function hud.draw_arrange_button(state)
    local hand = state.player_hand
    local count = #hand.best_combinations

    love.graphics.setFont(state.fonts.base)
    ui.draw_button(state.layout.arrange_button, "MELDS " .. hand.index_of_combination .. "/" .. count,
                   count > 1 and ARRANGE_AVAILABLE_COLOR or ARRANGE_UNAVAILABLE_COLOR)
end

-- Draws the match totals: the opponent's above their cards, ours below our cards, and the number of cards
-- left in the stock under the stock.
function hud.draw_scores(state)
    local info = state.layout

    love.graphics.setColor(1, 1, 1, 1)

    if state.has_started_first_game then
        local deck = state.deck
        local deck_width = info.deck_texture:getWidth() * deck.scaleX
        local deck_height = info.deck_texture:getHeight() * deck.scaleY

        love.graphics.setFont(state.fonts.small)
        love.graphics.printf(tostring(state.stock_count), deck.x, deck.y + deck_height + 6, deck_width,
                             "center")
    end

    love.graphics.setFont(state.fonts.number)

    love.graphics.printf(state.opponent_total_score, 0, info.opponent_y - 30 * scale, love.graphics.getWidth(), "center")
    love.graphics.printf(state.my_total_score, 0, info.hand_y + info.card_height + 15 * scale, love.graphics.getWidth(), "center")
end

return hud
