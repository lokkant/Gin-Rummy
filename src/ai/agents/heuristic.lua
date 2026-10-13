-- The rule-of-thumb brain of the medium computer player (ai/agents/medium.lua): it scores draws and discards
-- with the evaluations of ai/heuristics.lua and plays the best one. The numbers it plays with are passed in
-- (see `params` below), so variations are easy to try. Not an agent by itself; use
-- require("ai/agents/heuristic").build(options, params).
--
-- params: knock_limits (the limits for heuristics.knock_ok), potential_weight (how much the promise of the
-- loose cards counts against deadwood), danger_weight (how much a card the opponent could use costs when
-- thrown away), stock_gain (the assumed gain of a stock draw, in points of score), pile_margin (how much
-- better the pile must be than the stock), blunder_chance (0..1: how often the discard is a random one of the
-- three best instead of the best, a human slip).

local rules = require "ai/rules"
local heuristics = require "ai/heuristics"

local heuristic = {}

-- Creates an agent with the given parameters; options.random is a function returning a number in [0, 1)
-- (default love.math.random).
function heuristic.build(options, params)
    options = options or {}

    local self = {}
    local random = options.random or love.math.random

    -- Takes the top of the pile when the best hand it can lead to scores better than the hand we hold plus
    -- the average gain of a stock card.
    function self:choose_draw(view)
        local pile_score = heuristics.score_taking_pile(view, params)
        if pile_score == nil then return "stock" end

        local stock_score = heuristics.score_hand(view, params) + params.stock_gain

        if pile_score > stock_score + params.pile_margin then return "discard" end
        return "stock"
    end

    -- Knocks when the rules allow it and heuristics.knock_ok agrees; otherwise throws the card with the best
    -- score.
    function self:choose_turn_end(view)
        local forbidden = view.turn.forbidden_discard
        local knocks = rules.knock_options(view.me.hand, forbidden)

        if #knocks > 0 and heuristics.knock_ok(knocks[1], view, params.knock_limits) then
            return {kind = "knock", card = knocks[1].card}
        end

        local ranked = heuristics.rank_discards(view.me.hand, view, forbidden, params)

        if random() < (params.blunder_chance or 0) then
            return {kind = "discard", card = ranked[math.min(#ranked, math.floor(random() * 3) + 1)].card}
        end

        return {kind = "discard", card = ranked[1].card}
    end

    -- Lays off the card that lowers the remaining deadwood most, as long as one does.
    function self:choose_layoff(view)
        local best = heuristics.best_layoff(view)
        if best == nil then return nil end

        return {card = best.card, meld_index = best.meld_index}
    end

    return self
end

return heuristic
