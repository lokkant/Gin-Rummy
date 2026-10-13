-- The simple computer player: a beginner. It takes the top of the pile only when that card goes straight into
-- a meld (and now and then picks the pile or the stock at random), throws away its highest loose card most of
-- the time and a random loose card otherwise (it never breaks a meld on purpose), knocks when it may only
-- some of the times (a gin always) and misses some of the layoffs. It makes small mistakes but never an
-- illegal move. Created with require("ai/agents/easy").new(options); options.random is a function returning a
-- number in [0, 1) (default love.math.random).

local rules = require "ai/rules"

local easy = {}

-- Chance (0..1) of taking a random source instead of reasoning, of throwing the highest loose card (instead
-- of a random one), of knocking when a knock is allowed, and of laying off a card that fits.
local RANDOM_DRAW_CHANCE = 0.2
local HIGHEST_DISCARD_CHANCE = 0.6
local KNOCK_CHANCE = 0.6
local LAYOFF_CHANCE = 0.8

-- Creates the agent.
function easy.new(options)
    options = options or {}

    local self = {}
    local random = options.random or love.math.random

    -- Returns true when `name` is in the list.
    local function contains(list, name)
        for _, item in ipairs(list) do
            if item == name then return true end
        end
        return false
    end

    -- Takes the pile only if its top card would be part of a meld; sometimes just guesses.
    function self:choose_draw(view)
        local top = view.table.top
        if top == nil then return "stock" end

        if random() < RANDOM_DRAW_CHANCE then
            return random() < 0.5 and "discard" or "stock"
        end

        local hand = {top}
        for _, name in ipairs(view.me.hand) do table.insert(hand, name) end

        if contains(rules.analyse(hand).deadwood_cards, top) then return "stock" end
        return "discard"
    end

    -- Knocks sometimes (always with gin); otherwise throws a loose card: the highest, or a random one.
    function self:choose_turn_end(view)
        local forbidden = view.turn.forbidden_discard
        local knocks = rules.knock_options(view.me.hand, forbidden)

        if #knocks > 0 and (knocks[1].is_gin or random() < KNOCK_CHANCE) then
            return {kind = "knock", card = knocks[1].card}
        end

        local loose = {}
        for _, name in ipairs(rules.analyse(view.me.hand).deadwood_cards) do
            if name ~= forbidden then table.insert(loose, name) end
        end

        -- every other card is melded: take the legal discard that costs least
        if #loose == 0 then
            return {kind = "discard", card = rules.discard_options(view.me.hand, forbidden)[1].card}
        end

        if random() < HIGHEST_DISCARD_CHANCE then
            table.sort(loose, function(a, b)
                local value_a, value_b = rules.get_value(a), rules.get_value(b)
                if value_a ~= value_b then return value_a > value_b end
                return a < b
            end)
            return {kind = "discard", card = loose[1]}
        end

        return {kind = "discard", card = loose[math.floor(random() * #loose) + 1]}
    end

    -- Lays off a card that fits, most of the times; stops early now and then (and when nothing fits).
    function self:choose_layoff(view)
        local found = rules.layoff_options(view.layoff.hand, view.layoff.melds)[1]
        if found == nil or random() >= LAYOFF_CHANCE then return nil end

        return {card = found.card, meld_index = found.meld_index}
    end

    return self
end

return easy
