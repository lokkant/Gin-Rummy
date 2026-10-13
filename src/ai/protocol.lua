-- The adapter between the game's JSON protocol (documented at the top of server.lua) and the computer
-- player's own vocabulary: server messages become EVENTS for ai/tracker.lua, the driver's ACTIONS become
-- messages. It is the only file of ai/ that knows the shape of the messages, so a different transport or a
-- changed protocol touches this file alone. Pure functions, no state of its own.
--
-- Actions (what the driver sends; the agents' answers are turned into these):
--   {kind = "draw", from = "stock" | "discard"}     take a card
--   {kind = "discard", card = name}                 throw a card away (ends the turn)
--   {kind = "knock", card = name, melds = {{name}}} knock, throwing `card` away
--   {kind = "layoff", card = name, meld_index = n}  lay a card onto the knocker's n-th meld
--   {kind = "finish_layoff"}                        the defender is done
--   {kind = "turn_started"}                         "I have seen that it is my turn" (starts the turn clock)
--   {kind = "rematch", answer = boolean}            the answer to "play again?"

local protocol = {}

-- Returns a copy of the message with the field `type` set to `kind`: the event that carries all its fields.
local function as_event(message, kind)
    local event = {type = kind}
    for key, value in pairs(message) do
        if key ~= "type" then event[key] = value end
    end
    return event
end

-- One function per server message type: handlers[type](message, view) returns a list of events. `view` is the
-- tracker's view (needed where the same message means different things at different times).
local handlers = {}

-- A new match starts.
function handlers.new_game(message)
    return {{type = "match_started", time_factor = message.time_factor}}
end

-- The next round starts.
function handlers.new_round(message)
    return {{type = "round_started", time_factor = message.time_factor}}
end

-- We get a card: from the deal while it lasts, from our own stock draw afterwards.
function handlers.get_card_from_deck(message, view)
    if view.round.dealing then
        return {{type = "card_dealt", card = message.card}}
    end
    return {{type = "we_drew", card = message.card, from = "stock"}}
end

-- The opponent gets a hidden card: in the deal, or from the stock.
function handlers.opponent_get_card_from_deck(message, view)
    if view.round.dealing then
        return {{type = "opponent_card_dealt"}}
    end
    return {{type = "opponent_drew_stock"}}
end

-- The face-up card that starts the discard pile.
function handlers.update_discard_pile(message)
    return {{type = "upcard", card = message.card}}
end

-- Our turn begins.
function handlers.is_my_turn(message)
    if message.answer == false then return {} end

    return {{type = "turn_started", limits = message.limits, hand = message.hand,
             opponent_cards = message.opponent_cards}}
end

-- The opponent took the top of the pile; the message does not name the card, but it was the top one.
function handlers.opponent_get_card_from_discard_pile(message, view)
    return {{type = "opponent_drew_discard", card = view.table.top}}
end

-- The opponent threw a card onto the pile.
function handlers.opponent_place_card_to_discard_pile(message)
    return {{type = "opponent_discarded", card = message.card}}
end

-- Someone knocked: this is the knocker's discard.
function handlers.knock_discard(message)
    return {{type = "knock_seen", card = message.card, mine = message.mine}}
end

-- Both players go to the layoff phase.
function handlers.layoff_phase(message)
    return {{type = "layoff_started", role = message.role, melds = message.combinations,
             leftovers = message.knocker_deadwood, hand = message.defender_hand}}
end

-- The server's real layoff state after it refused one of our layoff messages.
function handlers.layoff_sync(message)
    return {{type = "layoff_correction", role = message.role, melds = message.combinations,
             leftovers = message.knocker_deadwood, hand = message.defender_hand}}
end

-- The defender put a card onto one of our melds.
function handlers.opponent_layoff(message)
    return {{type = "opponent_laid_off", card = message.card, meld_index = message.meld_index}}
end

-- The round was scored.
function handlers.round_result(message)
    return {as_event(message, "round_result")}
end

-- The match is over (or the opponent left).
function handlers.game_over(message)
    return {{type = "match_over", won = message.you_won, opponent_left = message.opponent_disconnected}}
end

-- The opponent refused a rematch.
function handlers.opponent_declined_rematch(message, view)
    return {{type = "match_over", won = view.match.won, opponent_left = true}}
end

-- The server's real table after it refused one of our moves.
function handlers.sync(message)
    return {{type = "correction", your_hand = message.your_hand, discard_pile = message.discard_pile,
             opponent_cards = message.opponent_cards, is_my_turn = message.is_my_turn,
             taken_from_discard = message.taken_from_discard}}
end

-- Turns one server message into a list of events (empty for messages the player does not need).
function protocol.to_events(message, view)
    local handler = handlers[message.type]
    if handler == nil then return {} end

    return handler(message, view)
end

-- Turns an action (see the top of the file) into the message that is sent to the server.
function protocol.to_message(action)
    local kind = action.kind

    if kind == "draw" then
        return {type = action.from == "discard" and "get_card_from_discard_pile" or "get_card_from_deck"}
    elseif kind == "discard" then
        return {type = "put_card_to_discard_pile", card = action.card}
    elseif kind == "knock" then
        return {type = "knock", discard = action.card, combinations = action.melds}
    elseif kind == "layoff" then
        return {type = "layoff_card", card = action.card, meld_index = action.meld_index}
    elseif kind == "finish_layoff" then
        return {type = "finish_layoff"}
    elseif kind == "turn_started" then
        return {type = "turn_started"}
    elseif kind == "rematch" then
        return {type = "rematch_response", answer = action.answer == true}
    end

    error("unknown action " .. tostring(kind))
end

-- Returns the events that an action changes in our own view at once. The server confirms only some of our
-- moves (a stock draw is answered with the card), the others it just executes, so the view is updated when
-- the action is sent; if the server refuses, its correction puts the view right.
function protocol.local_events(action, view)
    local kind = action.kind

    if kind == "draw" and action.from == "discard" then
        return {{type = "we_drew", from = "discard", card = view.table.top}}
    elseif kind == "discard" then
        return {{type = "we_discarded", card = action.card}}
    elseif kind == "knock" then
        return {{type = "we_knocked", card = action.card}}
    elseif kind == "layoff" then
        return {{type = "we_laid_off", card = action.card, meld_index = action.meld_index}}
    end

    return {}
end

return protocol
