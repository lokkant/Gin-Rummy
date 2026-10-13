-- The strong computer player. Where the medium one scores its cards by rules of thumb, this one works out
-- what a move is worth: for every discard it computes the deadwood it can expect to be left with after the
-- next draw, averaged over every card that may still come (the unseen ones, counted from everything the
-- player has seen), and throws the card that leaves the best expectation, with a penalty for cards the
-- opponent has shown they want. It takes the top of the pile when that gives a lower deadwood than the stock
-- is expected to (a little more readily when the card would help the opponent) and knocks at the moment the
-- limits of PARAMS say, which weigh the risk of an undercut. Created with
-- require("ai/agents/strong").new(options).

local rules = require "ai/rules"
local heuristics = require "ai/heuristics"

local strong = {}

-- The numbers of this player: danger_weight (points a card that helps the opponent costs when thrown away),
-- pile_margin (how many points of deadwood the pile must be better than the stock), deny_bonus (points the
-- pile gains when its card would help the opponent), candidates / slack (a discard is only valued in detail
-- when it is among the `candidates` best by deadwood and at most `slack` points worse than the best), and
-- knock_limits (see heuristics.knock_ok).
local PARAMS = {
    danger_weight = 1.0,
    pile_margin = 0,
    deny_bonus = 1.0,
    candidates = 7,
    slack = 8,
    knock_limits = {{4, 99}, {7, 99}, {10, 8}}
}

-- Creates the agent. options.params replaces entries of PARAMS (for experiments); options.random is not used.
function strong.new(options)
    options = options or {}

    local params = {}
    for key, value in pairs(PARAMS) do params[key] = value end
    for key, value in pairs(options.params or {}) do params[key] = value end

    local self = {}

    -- Returns a copy of the hand with `card` added.
    local function with_card(hand, card)
        local copy = {card}
        for _, name in ipairs(hand) do table.insert(copy, name) end
        return copy
    end

    -- Takes the pile if the deadwood it leads to (after the best discard) beats the deadwood we expect from a
    -- stock card.
    function self:choose_draw(view)
        local top = view.table.top
        if top == nil then return "stock" end

        local unseen = heuristics.unseen_list(view)
        local pile_deadwood = rules.discard_options(with_card(view.me.hand, top), top)[1].deadwood
        local stock_deadwood = heuristics.expected_deadwood(view.me.hand, unseen)

        local bonus = heuristics.danger(top, view) >= 2 and params.deny_bonus or 0

        if pile_deadwood - bonus < stock_deadwood - params.pile_margin then return "discard" end
        return "stock"
    end

    -- Knocks when the rules allow it and the limits agree; otherwise throws the card that leaves the lowest
    -- expected deadwood after the next draw.
    function self:choose_turn_end(view)
        local forbidden = view.turn.forbidden_discard
        local knocks = rules.knock_options(view.me.hand, forbidden)

        if #knocks > 0 and heuristics.knock_ok(knocks[1], view, params.knock_limits) then
            return {kind = "knock", card = knocks[1].card}
        end

        local options_list = rules.discard_options(view.me.hand, forbidden)
        local unseen = heuristics.unseen_list(view)
        local best, best_score

        for index, option in ipairs(options_list) do
            local best_deadwood = options_list[1].deadwood
            if index > params.candidates or option.deadwood > best_deadwood + params.slack then break end

            local rest = {}
            for _, name in ipairs(view.me.hand) do
                if name ~= option.card then table.insert(rest, name) end
            end

            local expected = heuristics.expected_deadwood(rest, unseen)
            local score = -expected - params.danger_weight * heuristics.danger(option.card, view) -
                          0.02 * option.deadwood

            if best == nil or score > best_score then
                best, best_score = option, score
            end
        end

        return {kind = "discard", card = best.card}
    end

    -- Lays off the card that lowers the remaining deadwood most, as long as one does.
    function self:choose_layoff(view)
        local best = heuristics.best_layoff(view)
        if best == nil then return nil end

        return {card = best.card, meld_index = best.meld_index}
    end

    return self
end

return strong
