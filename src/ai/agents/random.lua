-- The placeholder computer player: it always plays a legal move, but with hardly a plan. It draws mostly from
-- the stock, discards the card that leaves the least deadwood two times out of three and a random card
-- otherwise (so that rounds do end with a knock now and then), knocks nearly always when the rules allow it
-- and lays off the first card that fits. Its job is to prove the bridge (the driver, the protocol and the
-- game agree on every move) and to fill matches in the tests; the real levels come later. Create it with
-- require("ai/agents/random").new(options) (options.random: a function returning a number in [0, 1),
-- default love.math.random).

local rules = require "ai/rules"

local random_agent = {}

-- Chance (0..1) to take the top of the pile instead of a stock card, to knock when a knock is allowed and
-- to discard the best card instead of a random one.
local TAKE_PILE_CHANCE = 0.3
local KNOCK_CHANCE = 0.9
local BEST_DISCARD_CHANCE = 0.67

-- Creates the agent.
function random_agent.new(options)
    options = options or {}

    local self = {}
    local random = options.random or love.math.random

    -- Draws from the pile now and then, otherwise from the stock.
    function self:choose_draw(view)
        if view.table.top ~= nil and random() < TAKE_PILE_CHANCE then return "discard" end
        return "stock"
    end

    -- Knocks nearly always when it may; otherwise discards the best card or a random one (never the one taken
    -- from the pile).
    function self:choose_turn_end(view)
        local knocks = rules.knock_options(view.me.hand, view.turn.forbidden_discard)

        if #knocks > 0 and random() < KNOCK_CHANCE then
            return {kind = "knock", card = knocks[1].card}
        end

        if random() < BEST_DISCARD_CHANCE then
            local best = rules.discard_options(view.me.hand, view.turn.forbidden_discard)[1]
            return {kind = "discard", card = best.card}
        end

        local candidates = {}
        for _, name in ipairs(view.me.hand) do
            if name ~= view.turn.forbidden_discard then table.insert(candidates, name) end
        end

        return {kind = "discard", card = candidates[math.floor(random() * #candidates) + 1]}
    end

    -- Lays off the most valuable card that fits, until none does.
    function self:choose_layoff(view)
        local found = rules.layoff_options(view.layoff.hand, view.layoff.melds)[1]
        if found == nil then return nil end

        return {card = found.card, meld_index = found.meld_index}
    end

    return self
end

return random_agent
