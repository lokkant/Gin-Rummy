-- The spectator scene (client): a person who joined a game as the third one (the host allowed spectators, see
-- config.allow_spectators in config.lua) watches the table with the same animations the players see: cards
-- fly from the stock to a hand, from a hand to the discard pile, the knock card goes face down and a pause
-- follows, the layoff turns the cards face up and the laid-off cards move to the melds, the round result
-- appears on a banner. The server tells what happens with events of their own ("spec_*", see server.lua);
-- they wait in a queue and are shown one by one, like the messages of the game scene (client/messages.lua).
-- When the host lets spectators see all the cards the hands are face up, else the cards are face down until
-- the layoff or the end of the round turns them over. A snapshot of the whole table ("spectate_state") puts
-- the view right on entering. The scene keeps the connection the game scene made; ESC or LEAVE goes back
-- to the address menu. Nothing is sent but the request for the snapshot: a spectator can not move.

local love = require "love"
local network = require "network"
local ui = require "ui"
local felt = require "client/felt"
local layout = require "client/layout"
local sounds = require "client/sounds"
require 'cards_database'
require 'animations'

local Scene = {}

-- Seconds of suspense after the knocking card has landed, and the seconds the banner of a round result
-- stays (the queue waits for both); the cards of the deal (ten for each player), and the pause after the
-- last card of the deal has settled before the first move is shown.
local KNOCK_PAUSE = 2
local RESULT_SECONDS = 6
local DEAL_CARDS = 20
local DEAL_END_PAUSE = 0.5

-- The events that show a move: the first of them is held back after a deal until the cards have settled.
local MOVES = {
    spec_draw_deck = true, spec_draw_discard = true, spec_discard = true, spec_knock_discard = true
}
-- The events in which a player takes a card: the next event waits until the card has reached the hand and
-- DRAW_STEP_PAUSE seconds have passed, so a draw and the discard after it never fly at the same time.
local DRAWS = {spec_draw_deck = true, spec_draw_discard = true}
local DRAW_STEP_PAUSE = 0.6

-- The cards in a full stock.
local STOCK_SIZE = 52

-- The colours: the label of the player to move is yellow, LEAVE is dark red.
local TURN_COLOR = {1, 0.85, 0.4}
local LEAVE_COLOR = {0.55, 0.15, 0.15, 1}

-- The fonts (made once) and the table (made when the scene is entered): st.hands = {lower hand, upper hand}
-- (the first player's is the lower one), and the fields of client/layout.lua (deck, discard_pile, layout,
-- opponent_card_reference).
local fonts
local st

-- Names of all 52 cards; a hidden card borrows a random one (see add_hidden_card).
local card_names = get_card_names()

-- Shallow copy of a table's fields; used to clone the reference card back.
local function copy(original)
    local copy_t = {}
    for key, value in pairs(original) do copy_t[key] = value end
    return copy_t
end

-- Returns the name ("7_heart") of a card object.
local function name_of(card)
    return card.rank .. "_" .. card.suit
end

-- Makes a hand of the table: a fan of cards like the opponent's of the game scene. The upper hand (is_upper)
-- is the opponent's hand itself, the lower one fans the other way round (its ends sink), and both can
-- give a card back by its name (remove_named) and take a card into a meld of a layoff (add_to_meld).
local function make_hand(is_upper)
    local hand = OpponentHand(0, 0)

    if not is_upper then
        -- Moves every card towards its slot, like OpponentHand:update but with the arc turned down.
        function hand:update(dt, speed)
            for i, card in ipairs(self.cards) do
                local width = card:get_width() / 1.5
                local total_width = width * #self.cards
                local center_index = (#self.cards + 1) / 2
                local fan_offset = (math.abs(i - center_index) / math.max(#self.cards / 2, 1)) * 20

                card:move_to(dt, speed, self.x - total_width / 2 + (i - 1) * width, self.y + fan_offset)
            end
        end
    end

    -- Removes and returns the card called `name`, or nil when the hand has none of that name.
    function hand:remove_named(name)
        for i, card in ipairs(self.cards) do
            if name_of(card) == name then
                self.meld_of[card] = nil
                return table.remove(self.cards, i)
            end
        end

        return nil
    end

    -- Puts `card` (laid off) after the last card of the meld number `meld_index` of this hand and outlines
    -- it like that meld; the card flies there from where it is.
    function hand:add_to_meld(card, meld_index)
        local position = #self.cards

        for i, other in ipairs(self.cards) do
            if self.meld_of[other] == meld_index then position = i end
        end

        table.insert(self.cards, position + 1, card)
        self.meld_of[card] = meld_index
    end

    return hand
end

-- Makes the fonts the first time they are needed.
local function prepare_fonts()
    if fonts ~= nil then return end

    fonts = {
        label = love.graphics.newFont("ArchivoBlack-Regular.ttf", 28),
        note = love.graphics.newFont("ArchivoBlack-Regular.ttf", 34),
        small = love.graphics.newFont("ArchivoBlack-Regular.ttf", 18),
        button = love.graphics.newFont("ArchivoBlack-Regular.ttf", 22)
    }
end

-- Puts the two hands where they belong for a window w pixels wide: the first player's at the bottom, the
-- second player's at the top.
local function place_hands(w)
    st.hands[1].x, st.hands[1].y = w / 2, st.layout.hand_y
    st.hands[2].x, st.hands[2].y = w / 2, st.layout.opponent_y
end

-- Clears the table for a new round (or match, `is_match`): hands, pile, banner and the flags of the deal. The
-- scores are zero in a new match.
local function reset_table(is_match)
    for _, hand in ipairs(st.hands) do hand:reset() end
    st.discard_pile:reset()
    st.animations:cancel("round_result")
    st.stock = STOCK_SIZE
    st.deal_cards_left = DEAL_CARDS
    st.is_deal_pause_due = true
    st.banner = nil
    st.caption = nil
    st.layoff = nil
    st.turn = nil

    if is_match then
        st.scores = {0, 0}
        st.is_over = false
        st.final = nil
    end
end

-- Scene entry (SceneManager.switch("spectate")): the table is made and the server is asked for the whole
-- table, since the events that came while the game scene was still on screen were not kept.
function Scene.load()
    prepare_fonts()

    st = {
        hands = {make_hand(false), make_hand(true)}, animations = Animations(), pending = {}, scores = {0, 0},
        is_started = false, waiting = true, sees_all = false
    }
    layout.create(st)
    place_hands(love.graphics.getWidth())
    reset_table(true)

    network.send({type = "spectate_request"})
end

-- Re-lays the table out after a window resize.
function Scene.resize(w, h)
    if st == nil then return end

    layout.apply(st, w, h)
    place_hands(w)

    for _, hand in ipairs(st.hands) do
        for _, card in ipairs(hand.cards) do card:set_scale(layout.card_scale(), layout.card_scale()) end
    end
end

-- Adds a face-down card to a hand (1 = the first player's): a clone of the reference card back, starting at
-- (x, y) and sliding to its slot; it gets a random rank and suit that are never shown, so that it slides to
-- a random place in the sorted hand, like a card in a real hand (see add_opponent_card in
-- client/messages.lua).
local function add_hidden_card(player, x, y)
    local card = copy(st.opponent_card_reference)

    card.wobble_seed = love.math.random() * 2 * math.pi
    card.rank, card.suit = string.match(card_names[love.math.random(#card_names)], "([%w]+)_([%a]+)")
    card:set_position(x, y)
    st.hands[player]:add_card(card)
end

-- Adds a card to a hand, starting at (x, y): the real card when its name is known (the spectators see all the
-- cards), else a face-down one.
local function add_card(player, name, x, y)
    if name == nil then
        add_hidden_card(player, x, y)
        return
    end

    local card = get_card(name)
    card:set_position(x, y)
    card:set_scale(layout.card_scale(), layout.card_scale())
    st.hands[player]:add_card(card)
end

-- Flies a card to the discard pile; options (tag, blocking, on_finish) go to Animations:move_card. The pile
-- position is asked again every frame, so the card still lands correctly after a window resize.
local function fly_to_pile(card, options)
    st.animations:move_card(card, function() return st.discard_pile:get_position() end,
                            layout.get_card_speed(), options)
end

-- Takes a card out of a hand for a flight to the pile: the card of that name when the hand shows real cards
-- (the spectators see all), else a random face-down one (or a fresh card back when the hand is empty).
local function take_from_hand(player, name)
    local hand = st.hands[player]
    local card

    if name ~= nil then card = hand:remove_named(name) end
    if card == nil then card = hand:remove_random_card() end

    return card or copy(st.opponent_card_reference)
end

-- Turns a hand face up: `names` are its cards in display order, `melds` lists of names (the cards of a meld
-- get its coloured outline). The real cards take the places of the hidden ones.
local function reveal_hand(player, names, melds)
    local by_name, cards = {}, {}

    for _, name in ipairs(names) do
        local card = get_card(name)

        card:set_scale(layout.card_scale(), layout.card_scale())
        by_name[name] = card
        table.insert(cards, card)
    end

    local meld_cards = {}
    for _, meld in ipairs(melds) do
        local list = {}
        for _, name in ipairs(meld) do table.insert(list, by_name[name]) end
        table.insert(meld_cards, list)
    end

    st.hands[player]:reveal(cards, meld_cards)
end

-- True when every card of both hands has arrived at its place.
local function are_hands_settled()
    for _, hand in ipairs(st.hands) do
        for _, card in ipairs(hand.cards) do
            if not card.is_active then return false end
        end
    end

    return true
end

-- One function per event: handlers[type](message). Message fields: see server.lua.
local handlers = {}

-- A new match: the scores are zero.
function handlers.spec_new_game()
    reset_table(true)
    st.waiting = false
    st.is_started = true
end

-- A new round: the table is clear, the cards of the deal follow.
function handlers.spec_new_round()
    reset_table(false)
    st.waiting = false
end

-- A card of the deal goes to a hand (the real card only when the spectators see all of them).
function handlers.spec_deal(message)
    add_card(message.player, message.card, st.deck:get_position())
    sounds.play_card(1, false)
    st.stock = st.stock - 1
    st.deal_cards_left = math.max(0, st.deal_cards_left - 1)
end

-- The face-up card that starts the round.
function handlers.spec_discard_pile(message)
    st.discard_pile:add_card(get_card(message.card))
    st.stock = st.stock - 1
end

-- It is this player's move.
function handlers.spec_turn(message)
    st.turn = message.player
end

-- A player took the top card of the stock.
function handlers.spec_draw_deck(message)
    add_card(message.player, message.card, st.deck:get_position())
    sounds.play_card(1, false)
    st.stock = math.max(0, st.stock - 1)
end

-- A player took the top card of the discard pile: it leaves the pile and slides into the hand (a face-down
-- card unless the spectators see all).
function handlers.spec_draw_discard(message)
    st.discard_pile:remove_top_card()
    add_card(message.player, st.sees_all and message.card or nil, st.discard_pile:get_position())
    sounds.play_card(1, false)
end

-- A player discards: the card flies to the pile and the real face-up card replaces it when it lands. The
-- flight is tagged "discard_pile" and does not block.
function handlers.spec_discard(message)
    local flying_card = take_from_hand(message.player, st.sees_all and message.card or nil)
    local placed_card = get_card(message.card)

    fly_to_pile(flying_card, {
        tag = "discard_pile",
        on_finish = function()
            st.discard_pile:add_card(placed_card)
            sounds.play_card(1, false)
        end
    })
end

-- A player knocks: the knock card flies face down to the pile, then a suspense pause follows; both block the
-- queue, so the layoff or the result comes after them.
function handlers.spec_knock_discard(message)
    local flying_card = take_from_hand(message.player, st.sees_all and message.card or nil)

    st.caption = string.format("Player %d knocks!", message.player)

    fly_to_pile(flying_card, {
        blocking = true,
        on_finish = function()
            st.discard_pile:add_card(flying_card)
            sounds.play_card(1, false)
            st.animations:delay(KNOCK_PAUSE, {blocking = true})
        end
    })
end

-- The layoff begins: the cards of both players are face up (the knocker's melds outlined, in the order of
-- the melds and then the leftover cards).
function handlers.spec_layoff_phase(message)
    local knocker = message.knocker
    local defender = knocker == 1 and 2 or 1
    local names = {}

    for _, meld in ipairs(message.melds) do
        for _, name in ipairs(meld) do table.insert(names, name) end
    end
    for _, name in ipairs(message.deadwood) do table.insert(names, name) end

    reveal_hand(knocker, names, message.melds)

    local defender_cards = {}
    for _, name in ipairs(message.hands[defender]) do table.insert(defender_cards, get_card(name)) end
    table.sort(defender_cards, function(a, b) return a:is_lesser_than(b) end)

    local defender_names = {}
    for _, card in ipairs(defender_cards) do table.insert(defender_names, name_of(card)) end
    reveal_hand(defender, defender_names, {})

    st.layoff = {knocker = knocker}
    st.caption = string.format("Player %d may lay off cards on the melds of Player %d", defender, knocker)
end

-- The defender attached a card to a meld: it flies from their hand to the meld in the knocker's hand.
function handlers.spec_layoff_card(message)
    local defender = message.player
    local knocker = defender == 1 and 2 or 1
    local card = st.hands[defender]:remove_named(message.card) or get_card(message.card)

    card:set_scale(layout.card_scale(), layout.card_scale())
    st.hands[knocker]:add_to_meld(card, message.meld_index)
    sounds.play_card(1, false)
end

-- The round was scored: both hands turn face up with their melds, the banner shows what happened for a few
-- seconds (it blocks the queue, so the next deal waits) and the scores are updated.
function handlers.spec_round_result(message)
    for player = 1, 2 do
        reveal_hand(player, message.hands[player].cards, message.hands[player].melds)
    end

    st.scores = message.scores
    st.banner = message.lines
    st.caption = nil
    st.animations:cancel("round_result")
    st.animations:delay(RESULT_SECONDS, {
        tag = "round_result",
        blocking = true,
        on_finish = function() st.banner = nil end
    })
end

-- The match is over: who won stays on the screen until a new match starts.
function handlers.spec_game_over(message)
    st.scores = message.scores
    st.is_over = true
    st.final = string.format("PLAYER %d WINS THE MATCH", message.winner)
end

-- Puts the table right from the snapshot of the whole table: nothing is animated, the cards are where they
-- belong. A snapshot that says "waiting" empties the table.
local function apply_snapshot(view)
    reset_table(true)
    st.pending = {}
    st.is_started = true

    if view.waiting then
        st.waiting = true
        return
    end

    st.waiting = false
    st.sees_all = view.sees_all == true
    st.stock = view.stock
    st.scores = view.scores
    st.turn = view.turn
    st.is_over = view.is_over == true
    st.deal_cards_left = 0
    st.is_deal_pause_due = false

    for i = math.max(1, #view.discard - 1), #view.discard do
        st.discard_pile:add_card(get_card(view.discard[i]))
    end

    local x, y = st.deck:get_position()
    for player = 1, 2 do
        local hand = view.hands[player]

        if hand.cards ~= nil then
            for _, name in ipairs(hand.cards) do add_card(player, name, x, y) end
        else
            for _ = 1, hand.count do add_card(player, nil, x, y) end
        end
    end

    if view.layoff ~= nil then
        local knocker = view.layoff.knocker
        local names = {}

        for _, meld in ipairs(view.layoff.melds) do
            for _, name in ipairs(meld) do table.insert(names, name) end
        end
        for _, name in ipairs(view.layoff.deadwood) do table.insert(names, name) end

        reveal_hand(knocker, names, view.layoff.melds)
        st.layoff = {knocker = knocker}
        st.caption = string.format("Layoff: Player %d knocked", knocker)
    end

    -- the cards are in their slots at once
    for _, hand in ipairs(st.hands) do hand:update(1000, 1e9) end
end

-- Blocks the queue until every card of both hands is at rest and DRAW_STEP_PAUSE seconds have passed (the
-- pause also gives a card that has just been added the frame it needs to start moving).
local function hold_for_drawn_card()
    local remaining = DRAW_STEP_PAUSE

    st.animations:add({
        blocking = true,
        step = function(dt)
            remaining = remaining - dt

            return remaining <= 0 and are_hands_settled()
        end
    })
end

-- Handles at most one queued event per frame, and only while no blocking animation runs. The first move
-- after a deal waits until the dealt cards have settled and then a short pause follows. A new round or
-- match is shown behind a screen wipe (blocking), so the player never sees the cards vanish.
local function process_next()
    if st.animations:is_busy() or #st.pending == 0 then return end

    local message = st.pending[1]

    if st.is_deal_pause_due and st.deal_cards_left == 0 and MOVES[message.type] then
        if not are_hands_settled() then return end

        st.is_deal_pause_due = false
        st.animations:delay(DEAL_END_PAUSE, {blocking = true})
        return
    end

    table.remove(st.pending, 1)

    local handler = handlers[message.type]
    if handler == nil then return end

    if (message.type == "spec_new_round" or message.type == "spec_new_game") and st.is_started then
        st.animations:wait_for(function(done)
            SceneManager.flash(function()
                handler(message)
                done()
            end)
        end, {blocking = true})
    else
        handler(message)

        if DRAWS[message.type] then hold_for_drawn_card() end
    end
end

-- Per frame: reads what the server sent (a snapshot is applied at once and drops the events before it, the
-- events wait in the queue), moves the cards, advances the animations and shows the next event.
function Scene.update(dt)
    network.poll()

    local message = network.pop()
    while message do
        if message.type == "spectate_state" then
            apply_snapshot(message)
        elseif string.sub(message.type, 1, 5) == "spec_" then
            table.insert(st.pending, message)
        end

        message = network.pop()
    end

    for _, hand in ipairs(st.hands) do hand:update(dt, layout.get_card_speed()) end
    st.deck:set_count(st.stock)
    st.animations:update(dt)
    process_next()
end

-- Goes back to the address menu and drops the connection.
local function leave()
    network.close()
    SceneManager.switch("menu")
end

-- ESC leaves.
function Scene.keypressed(key)
    if key == "escape" then
        sounds.play_click()
        leave()
    end
end

-- A click on LEAVE leaves.
function Scene.mousepressed(x, y, button)
    if button ~= 1 then return end

    local w, h = love.graphics.getDimensions()

    if ui.point_in_rect(x, y, layout.get_side_button(w, h)) then
        sounds.play_click()
        leave()
    end
end

-- Draws the label of a player (the name and the score; yellow while it is their move), centred, the top edge
-- at y.
local function draw_label(number, y)
    local is_turn = st.turn == number and not st.is_over
    local text = string.format("PLAYER %d   %d", number, st.scores[number]) .. (is_turn and "   TURN" or "")
    local color = is_turn and TURN_COLOR or {1, 1, 1}

    love.graphics.setFont(fonts.label)
    love.graphics.setColor(color[1], color[2], color[3], 1)
    love.graphics.printf(text, 0, y, love.graphics.getWidth(), "center")
end

-- Draws a short text on a dark panel in the band x0..x1, centred on the height `middle`; a long text is
-- wrapped.
local function draw_note(text, x0, x1, middle)
    local font = fonts.note
    local width, lines = font:getWrap(text, x1 - x0 - 40)
    local height = #lines * font:getHeight()
    local panel_width = width + 40
    local panel_x = (x0 + x1) / 2 - panel_width / 2

    love.graphics.setColor(0, 0, 0, 0.6)
    love.graphics.rectangle("fill", panel_x, middle - height / 2 - 14, panel_width, height + 28, 10, 10)

    love.graphics.setFont(font)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.printf(text, panel_x + 20, middle - height / 2, panel_width - 40, "center")
end

-- Draws the banner of a round result in the middle of the window: the heading (the first line) large, the
-- other lines under it.
local function draw_banner(lines)
    local w, h = love.graphics.getDimensions()
    local width = fonts.note:getWidth(lines[1])
    local height = fonts.note:getHeight() + 10

    for i = 2, #lines do
        width = math.max(width, fonts.label:getWidth(lines[i]))
        height = height + fonts.label:getHeight() + 6
    end

    local panel_x, panel_y = (w - width) / 2 - 40, (h - height) / 2 - 24

    love.graphics.setColor(0, 0, 0, 0.78)
    love.graphics.rectangle("fill", panel_x, panel_y, width + 80, height + 48, 12, 12)

    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setFont(fonts.note)
    love.graphics.printf(lines[1], 0, panel_y + 24, w, "center")

    love.graphics.setFont(fonts.label)
    local y = panel_y + 24 + fonts.note:getHeight() + 10
    for i = 2, #lines do
        love.graphics.printf(lines[i], 0, y, w, "center")
        y = y + fonts.label:getHeight() + 6
    end
end

-- Draws the table: the cloth with its light, the stock and the discard pile, both hands, the flying cards,
-- the scores, a caption of what is going on, the banner of a result, the LEAVE button and a line that says
-- what this is.
function Scene.draw()
    local w, h = love.graphics.getDimensions()
    local info = st.layout

    felt.draw(felt.OPEN_LIGHTS, felt.OPEN_SPREAD)

    love.graphics.setFont(fonts.small)
    love.graphics.setColor(1, 1, 1, 0.7)
    love.graphics.print(st.sees_all and "SPECTATING - YOU SEE ALL THE CARDS" or "SPECTATING", 20, 14)

    love.graphics.setFont(fonts.button)
    ui.draw_button(layout.get_side_button(w, h), "LEAVE", LEAVE_COLOR)

    if st.waiting then
        local text = network.is_connected() and "Waiting for the players..." or "The connection is lost"

        love.graphics.setFont(fonts.label)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.printf(text, 0, h / 2 - fonts.label:getHeight() / 2, w, "center")
        return
    end

    st.deck:draw()
    st.discard_pile:draw()
    st.hands[2]:draw()
    st.hands[1]:draw()
    st.animations:draw()

    draw_label(2, info.opponent_y - 30 * scale)
    -- (the lower label is kept inside the window, in a small one it would be cut off)
    local label_height = fonts.label:getHeight()
    local lower_label_y = math.min(info.hand_y + info.card_height + 15 * scale, h - label_height - 4)
    draw_label(1, lower_label_y)

    -- the number of cards in the stock under it
    local deck_width = st.deck.texture:getWidth() * st.deck.scaleX
    local deck_height = st.deck.texture:getHeight() * st.deck.scaleY
    love.graphics.setFont(fonts.small)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.printf(tostring(st.stock), st.deck.x, st.deck.y + deck_height + 6, deck_width, "center")

    -- what is going on, left of the discard pile, between it and the stock
    local text = st.final or st.caption
    if text ~= nil then
        draw_note(text, st.deck.x + deck_width + 30, st.discard_pile.x - 30, h / 2)
    end

    if st.banner ~= nil then draw_banner(st.banner) end

    love.graphics.setColor(1, 1, 1, 1)
end

return Scene
