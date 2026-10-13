-- The computer player's memory of the game: it takes the transport-independent EVENTS (see the list below)
-- and keeps a `view` - plain data that describes what a player at the table can know - for the agents to
-- read.
-- It never sees the server's own state: only what the protocol told this player, plus the full discard pile
-- history (the pile is public, a human remembers it too). Used by ai/driver.lua; the agents in ai/agents/
-- only read the view and must not change it.
--
-- Events (tables with a `type`):
--   match_started {time_factor}                 a new match; scores 0
--   round_started {time_factor}                 the next round is dealt after this
--   card_dealt {card}                           we got a card in the deal
--   opponent_card_dealt                         the opponent got a hidden card in the deal
--   upcard {card}                               the face-up card that starts the discard pile (ends the deal)
--   turn_started {limits, hand, opponent_cards} our turn begins (draw phase); hand / opponent_cards optional
--   we_drew {card, from}                        we took `card` from "stock" or "discard" (phase -> discard)
--   we_discarded {card}                         we threw `card` away (our turn is over)
--   we_knocked {card}                           we knocked, discarding `card` (waiting for the result)
--   opponent_drew_stock                         the opponent took a hidden card from the stock
--   opponent_drew_discard {card}                the opponent took the top of the pile (the card is known)
--   opponent_discarded {card}                   the opponent threw `card` onto the pile
--   knock_seen {card, mine}                     the knocker's discard (mine = we knocked)
--   layoff_started {role, melds, leftovers, hand}  role "knocker" / "defender"; lists of card names
--   we_laid_off {card, meld_index}              we (defender) put `card` onto that meld
--   opponent_laid_off {card, meld_index}        the defender put `card` onto our meld
--   round_result {...}                          the round was scored (the round_result message's fields)
--   match_over {won, opponent_left}             the match ended
--   correction {your_hand, discard_pile, opponent_cards, is_my_turn, taken_from_discard}
--                                               the server's real table after it refused a move of ours
--   layoff_correction {role, melds, leftovers, hand}  the same for the layoff phase
--
-- The view (all card values are names like "7_heart"):
--   me         {hand, score}
--   opponent   {score, hand_size, known (taken from the pile and not thrown away yet), discarded (this round,
--               in order), passed_on (our discards that they did not pick up)}
--   table      {discard_pile (every card, bottom first), top, stock_count, unseen (set name -> true of the
--               cards that may be in the stock or in the opponent's hand)}
--   turn       {phase, drawn, source, forbidden_discard, limits}; phase is "idle" (not our turn), "draw",
--               "discard", "knocked", "layoff" or "over"
--   round      {number, time_factor, dealing}
--   layoff     nil, or {role, melds, leftovers, hand}
--   match      {over, won, opponent_left}
--   rules      {knock_max, gin_bonus, undercut_bonus, win_score}

require 'cards_database'

local tracker = {}

-- The scoring constants of the game (the same as in game.lua), for the agents' evaluations.
local RULES = {knock_max = 10, gin_bonus = 25, undercut_bonus = 25, win_score = 100}

-- Number of cards in the deck.
local DECK_SIZE = 52

local all_names = get_card_names()

-- Returns the index of `value` in the list, or nil.
local function index_of(list, value)
    for i, item in ipairs(list) do
        if item == value then return i end
    end
    return nil
end

-- Removes the first occurrence of `value` from the list; true if it was there.
local function remove_value(list, value)
    local index = index_of(list, value)
    if index == nil then return false end

    table.remove(list, index)
    return true
end

-- Returns a shallow copy of a list.
local function copy_list(list)
    local copy = {}
    for i, item in ipairs(list or {}) do copy[i] = item end
    return copy
end

-- Creates a tracker with an empty view (before the first match).
function tracker.new()
    local self = {}

    self.view = {
        me = {hand = {}, score = 0},
        opponent = {score = 0, hand_size = 0, known = {}, discarded = {}, passed_on = {}},
        table = {discard_pile = {}, top = nil, stock_count = DECK_SIZE, unseen = {}},
        turn = {phase = "idle"},
        round = {number = 0, time_factor = 1, dealing = false},
        layoff = nil,
        match = {over = false},
        rules = RULES
    }

    -- Our last discard, until the opponent has answered it (they take it, or draw from the stock): used to
    -- note which of our discards they passed on.
    local last_discard

    -- Recomputes the table figures that follow from the lists: the top of the pile, the stock size (the
    -- cards that are in neither hand nor on the pile) and the unseen set.
    local function refresh()
        local view = self.view
        local pile = view.table.discard_pile
        view.table.top = pile[#pile]

        local seen = {}
        for _, name in ipairs(view.me.hand) do seen[name] = true end
        for _, name in ipairs(pile) do seen[name] = true end
        for _, name in ipairs(view.opponent.known) do seen[name] = true end

        local unseen = {}
        for _, name in ipairs(all_names) do
            if not seen[name] then unseen[name] = true end
        end
        view.table.unseen = unseen

        view.table.stock_count = DECK_SIZE - #view.me.hand - view.opponent.hand_size - #pile
    end

    -- Starts a fresh round: empty hands and pile, the deal begins.
    local function reset_round(time_factor)
        local view = self.view
        view.me.hand = {}
        view.opponent.hand_size = 0
        view.opponent.known = {}
        view.opponent.discarded = {}
        view.opponent.passed_on = {}
        view.table.discard_pile = {}
        view.turn = {phase = "idle"}
        view.round.dealing = true
        view.round.time_factor = time_factor or view.round.time_factor
        view.layoff = nil
        last_discard = nil
        refresh()
    end

    -- Applies one event (see the list at the top of the file) to the view.
    function self:apply(event)
        local view = self.view
        local kind = event.type

        if kind == "match_started" then
            view.me.score = 0
            view.opponent.score = 0
            view.round.number = 1
            view.match = {over = false}
            reset_round(event.time_factor)
        elseif kind == "round_started" then
            view.round.number = view.round.number + 1
            reset_round(event.time_factor)
        elseif kind == "card_dealt" then
            table.insert(view.me.hand, event.card)
        elseif kind == "opponent_card_dealt" then
            view.opponent.hand_size = view.opponent.hand_size + 1
        elseif kind == "upcard" then
            table.insert(view.table.discard_pile, event.card)
            view.round.dealing = false
        elseif kind == "turn_started" then
            view.turn = {phase = "draw", limits = event.limits}

            -- The server's own count of our cards: a drifted view is put right here.
            if event.hand ~= nil then view.me.hand = copy_list(event.hand) end
            if event.opponent_cards ~= nil then view.opponent.hand_size = event.opponent_cards end
        elseif kind == "we_drew" then
            if event.from == "discard" then
                local pile = view.table.discard_pile
                table.remove(pile)
            end
            table.insert(view.me.hand, event.card)

            view.turn.phase = "discard"
            view.turn.drawn = event.card
            view.turn.source = event.from
            view.turn.forbidden_discard = event.from == "discard" and event.card or nil
        elseif kind == "we_discarded" then
            remove_value(view.me.hand, event.card)
            table.insert(view.table.discard_pile, event.card)
            view.turn = {phase = "idle"}
            last_discard = event.card
        elseif kind == "we_knocked" then
            view.turn.phase = "knocked"
        elseif kind == "opponent_drew_stock" then
            view.opponent.hand_size = view.opponent.hand_size + 1

            if last_discard ~= nil then
                table.insert(view.opponent.passed_on, last_discard)
                last_discard = nil
            end
        elseif kind == "opponent_drew_discard" then
            table.remove(view.table.discard_pile)
            view.opponent.hand_size = view.opponent.hand_size + 1
            table.insert(view.opponent.known, event.card)
            last_discard = nil
        elseif kind == "opponent_discarded" then
            view.opponent.hand_size = view.opponent.hand_size - 1
            remove_value(view.opponent.known, event.card)
            table.insert(view.opponent.discarded, event.card)
            table.insert(view.table.discard_pile, event.card)
        elseif kind == "knock_seen" then
            table.insert(view.table.discard_pile, event.card)
            if event.mine then
                remove_value(view.me.hand, event.card)
            else
                view.opponent.hand_size = view.opponent.hand_size - 1
                remove_value(view.opponent.known, event.card)
            end
            view.turn = {phase = "knocked"}
        elseif kind == "layoff_started" or kind == "layoff_correction" then
            view.turn = {phase = "layoff"}
            view.layoff = {
                role = event.role,
                melds = {},
                leftovers = copy_list(event.leftovers),
                hand = copy_list(event.hand)
            }
            for i, meld in ipairs(event.melds or {}) do view.layoff.melds[i] = copy_list(meld) end
        elseif kind == "we_laid_off" then
            remove_value(view.layoff.hand, event.card)
            table.insert(view.layoff.melds[event.meld_index], event.card)
        elseif kind == "opponent_laid_off" then
            remove_value(view.layoff.hand, event.card)
            table.insert(view.layoff.melds[event.meld_index], event.card)
        elseif kind == "round_result" then
            view.me.score = event.your_total_score or view.me.score
            view.opponent.score = event.opponent_total_score or view.opponent.score
            view.turn = {phase = "over"}
            view.layoff = nil
        elseif kind == "match_over" then
            view.match = {over = true, won = event.won, opponent_left = event.opponent_left}
            view.turn = {phase = "over"}
        elseif kind == "correction" then
            view.me.hand = copy_list(event.your_hand)
            view.table.discard_pile = copy_list(event.discard_pile)
            view.opponent.hand_size = event.opponent_cards or view.opponent.hand_size
            view.round.dealing = false

            if event.is_my_turn then
                -- 11 cards in hand: the draw of this turn is done and a discard (or knock) is due
                local taken = event.taken_from_discard
                local has_drawn = #view.me.hand >= 11
                view.turn = {phase = has_drawn and "discard" or "draw", limits = view.turn.limits,
                             forbidden_discard = taken, drawn = taken, source = taken and "discard" or nil}
            else
                view.turn = {phase = "idle"}
            end
        end

        refresh()
    end

    refresh()
    return self
end

return tracker
