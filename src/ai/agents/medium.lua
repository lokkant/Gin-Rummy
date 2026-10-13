-- The medium computer player: it keeps its deadwood low, prefers cards that can grow into melds when the
-- deadwood is equal, takes the pile when that card helps more than an average stock card, and knocks as soon
-- as the rules allow (10 points of deadwood or less) - eager, and easy to undercut. It does not watch the
-- opponent's cards and now and then (one discard in ten) throws a good card instead of the best one, like a
-- player who is not quite attentive. Created with require("ai/agents/medium").new(options).

local heuristic = require "ai/agents/heuristic"

local medium = {}

-- The numbers of this player (see ai/agents/heuristic.lua).
local PARAMS = {
    knock_limits = {{10, 99}},
    potential_weight = 0.25,
    danger_weight = 0,
    blunder_chance = 0.1,
    stock_gain = 2.0,
    pile_margin = 0.3
}

-- Creates the agent.
function medium.new(options)
    return heuristic.build(options, PARAMS)
end

return medium
