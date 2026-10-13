-- Knock decisions of the client (the server checks everything again): whether a knock is possible, which
-- card it would discard and what to send. With a card selected by a click (state.selected_card) the knock
-- throws that card away; without one it throws the card that leaves the least deadwood. Used by hud.lua
-- (button state and the number above it) and input.lua (click).

local network = require "network"

local knock = {}

-- The last answer of the full meld search for a selected card, kept until the hand or the selection
-- changes: {key, deadwood, melds}. The search takes a few milliseconds, evaluate runs every frame.
local cached_rest

-- Returns the names of the cards of a meld, as a list.
local function names_of(meld)
    local names = {}
    for _, card in ipairs(meld) do
        table.insert(names, card.rank .. "_" .. card.suit)
    end
    return names
end

-- Returns (deadwood, melds) of the hand without `selected`, melded as well as possible; melds are lists of
-- card names. Cached (see cached_rest).
local function get_rest_without(hand, selected)
    local parts = {selected.rank .. "_" .. selected.suit, "|"}
    for _, card in ipairs(hand.cards) do
        table.insert(parts, card.rank .. "_" .. card.suit)
    end
    local key = table.concat(parts, ",")

    if cached_rest == nil or cached_rest.key ~= key then
        local deadwood, melds = hand:get_knock_with(selected)
        local named = {}
        for _, meld in ipairs(melds) do table.insert(named, names_of(meld)) end

        cached_rest = {key = key, deadwood = deadwood, melds = named}
    end

    return cached_rest.deadwood, cached_rest.melds
end

-- Returns the shown meld arrangement as lists of card names for the knock message.
-- discard_card is thrown away by the knock, so it is left out of its meld.
function knock.build_combinations_message(state, discard_card)
    local combos = {}
    for _, meld in ipairs(state.player_hand:get_current_combination()) do
        local meld_names = {}
        for _, card in ipairs(meld) do
            if card ~= discard_card then
                table.insert(meld_names, card.rank .. "_" .. card.suit)
            end
        end
        table.insert(combos, meld_names)
    end
    return combos
end

-- Returns (plan, deadwood). The plan is {card, melds}: the card the knock would discard and the melds it
-- would claim (lists of names); it is nil when knocking is impossible: it needs 11 cards (after drawing) and
-- at most 10 points of deadwood left after the discard, and the card taken from the discard pile this turn
-- can't be thrown back. deadwood is the number the button should show (the one the knock would leave, or
-- the current one when no knock is possible). A selected card is the discard; the cards that stay are melded
-- again as well as possible, because throwing a card out of a meld breaks it. Without a selected card the
-- discard is the one that leaves the least deadwood.
function knock.get_plan(state)
    local hand = state.player_hand

    if #hand.cards ~= 11 then
        return nil, hand.score
    end

    local selected = state.selected_card

    if selected ~= nil then
        if selected == state.taken_from_discard then
            return nil, hand.score
        end

        local deadwood, melds = get_rest_without(hand, selected)

        -- More than 10 points left: a knock is not allowed.
        if deadwood > 10 then
            return nil, deadwood
        end

        return {card = selected, melds = melds}, deadwood
    end

    local discard_card, resulting_deadwood = hand:get_knock_discard(state.taken_from_discard)
    if discard_card == nil then
        return nil, hand.score
    end

    if resulting_deadwood > 10 then
        return nil, resulting_deadwood
    end

    return {card = discard_card, melds = knock.build_combinations_message(state, discard_card)},
           resulting_deadwood
end

-- Returns (discard_card, deadwood) of the knock the player would make now, or nil and the number to show
-- when there is none (see get_plan).
function knock.evaluate(state)
    local plan, deadwood = knock.get_plan(state)
    return plan and plan.card, deadwood
end

-- Sends the knock if it is allowed (see get_plan) and marks our turn as finished. Returns true when sent.
function knock.try_send(state)
    if not state.is_my_turn or state.is_game_over then return false end

    local plan = knock.get_plan(state)
    if plan == nil then return false end

    network.send({
        type = "knock",
        discard = plan.card.rank .. "_" .. plan.card.suit,
        combinations = plan.melds
    })
    state.is_my_turn = false

    return true
end

return knock
