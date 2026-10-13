-- Gin Rummy rules for the computer player (no graphics, no network): everything an agent needs to know about
-- melds, deadwood, legal knocks and legal layoffs, worked out on card NAMES ("7_heart"), the way the
-- protocol and the agents talk. The layoff checks use the global meld logic of best_melds.lua
-- (can_extend_meld, get_card_value) and get_card_data of cards_database.lua, which the server uses too, so
-- the agent and the server always agree on what a meld is. The search for the best melding of a hand is its
-- own, much faster one (bit masks; the server's best_combinations lists every arrangement, which the
-- agents do not need) and is checked against best_combinations in the tests. Used by ai/tracker.lua, the
-- agents in ai/agents/ and the tests. Results are cached by hand because the same hands come up again and
-- again.

require 'best_melds'
require 'cards_database'

local bit = require "bit"

local rules = {}

-- A knock needs at most this many points of deadwood left after the discard.
rules.KNOCK_MAX = 10

-- The cache of analyses: sorted hand text -> result, and how many entries it holds (it is emptied when it
-- grows too big).
local cache = {}
local cache_size = 0
local MAX_CACHE_SIZE = 20000

-- logic-only Card objects by name (made once)
local card_objects = {}

-- Returns the logic-only Card object (rank, suit, no texture) of a card name.
local function get_object(name)
    local card = card_objects[name]

    if card == nil then
        card = get_card_data(name)
        card_objects[name] = card
    end

    return card
end

-- Returns the rank text ("10", "K") of a card name.
function rules.get_rank(name)
    return string.match(name, "^([%w]+)_")
end

-- Returns the suit text ("heart") of a card name.
function rules.get_suit(name)
    return string.match(name, "_([%a]+)$")
end

-- Returns the deadwood value of a card name (A = 1, 2-10 face value, J/Q/K = 10).
function rules.get_value(name)
    return get_card_value({rank = rules.get_rank(name)})
end

-- Returns a copy of the list of names sorted alphabetically (a stable key and a stable meld order).
local function sorted_copy(names)
    local copy = {}
    for i, name in ipairs(names) do copy[i] = name end
    table.sort(copy)
    return copy
end

-- The position of each rank in a run (ace low, king high).
local RUN_POSITION = {A = 1, ["2"] = 2, ["3"] = 3, ["4"] = 4, ["5"] = 5, ["6"] = 6, ["7"] = 7, ["8"] = 8,
                      ["9"] = 9, ["10"] = 10, J = 11, Q = 12, K = 13}

-- Returns every meld that can be made of the cards `sorted` (a list of names) as a list of {mask, value}:
-- mask has bit i set for sorted[i], value is the points of the cards in it. A set is 3 or 4 cards of one
-- rank (all the triples of four are listed too); a run is 3 or more consecutive cards of one suit (every
-- stretch of a longer run is listed, because a card at an end may be needed elsewhere).
local function find_melds(sorted)
    local melds = {}
    local by_rank, by_suit = {}, {}

    for i, name in ipairs(sorted) do
        local rank, suit = rules.get_rank(name), rules.get_suit(name)
        by_rank[rank] = by_rank[rank] or {}
        table.insert(by_rank[rank], i)
        by_suit[suit] = by_suit[suit] or {}
        table.insert(by_suit[suit], i)
    end

    -- Adds the meld made of the cards at the given positions of `sorted`.
    local function add(positions)
        local mask, value = 0, 0
        for _, position in ipairs(positions) do
            mask = bit.bor(mask, bit.lshift(1, position - 1))
            value = value + rules.get_value(sorted[position])
        end
        table.insert(melds, {mask = mask, value = value})
    end

    for _, positions in pairs(by_rank) do
        local count = #positions

        if count == 3 then
            add(positions)
        elseif count == 4 then
            add(positions)
            for skip = 1, 4 do
                local triple = {}
                for index, position in ipairs(positions) do
                    if index ~= skip then table.insert(triple, position) end
                end
                add(triple)
            end
        end
    end

    for _, positions in pairs(by_suit) do
        table.sort(positions, function(a, b)
            return RUN_POSITION[rules.get_rank(sorted[a])] < RUN_POSITION[rules.get_rank(sorted[b])]
        end)

        for first = 1, #positions - 2 do
            local run = {positions[first]}

            for next_index = first + 1, #positions do
                local previous = RUN_POSITION[rules.get_rank(sorted[positions[next_index - 1]])]
                local current = RUN_POSITION[rules.get_rank(sorted[positions[next_index]])]
                if current ~= previous + 1 then break end

                table.insert(run, positions[next_index])
                if #run >= 3 then add(run) end
            end
        end
    end

    return melds
end

-- Returns the best way to meld a hand: {melds = {{name, ...}, ...}, deadwood_cards = {name, ...},
-- deadwood = points}. The melds are one of the equally good arrangements (each meld sorted by name); the
-- deadwood_cards are the cards in no meld. The result is cached and shared: do not change it.
function rules.analyse(hand)
    local sorted = sorted_copy(hand)
    local key = table.concat(sorted, ",")
    local cached = cache[key]
    if cached ~= nil then return cached end

    local all_melds = find_melds(sorted)

    -- Depth first over the choices of disjoint melds; remembers the arrangement that melds the most points.
    local best_value, best_choice = 0, {}
    local chosen = {}

    -- Tries every meld from index `start` on that does not touch the cards in `used` (a mask).
    local function search(start, used, value)
        if value > best_value then
            best_value = value
            best_choice = {unpack(chosen)}
        end

        for index = start, #all_melds do
            local meld = all_melds[index]

            if bit.band(meld.mask, used) == 0 then
                chosen[#chosen + 1] = index
                search(index + 1, bit.bor(used, meld.mask), value + meld.value)
                chosen[#chosen] = nil
            end
        end
    end

    search(1, 0, 0)

    local melds, in_meld = {}, {}
    local total = 0

    for _, name in ipairs(sorted) do total = total + rules.get_value(name) end

    for _, index in ipairs(best_choice) do
        local names = {}
        for position, name in ipairs(sorted) do
            if bit.band(all_melds[index].mask, bit.lshift(1, position - 1)) ~= 0 then
                table.insert(names, name)
                in_meld[name] = true
            end
        end
        table.insert(melds, names)
    end
    table.sort(melds, function(a, b) return a[1] < b[1] end)

    local deadwood = total - best_value

    local deadwood_cards = {}
    for _, name in ipairs(sorted) do
        if not in_meld[name] then table.insert(deadwood_cards, name) end
    end

    local result = {melds = melds, deadwood_cards = deadwood_cards, deadwood = deadwood}

    if cache_size >= MAX_CACHE_SIZE then
        cache = {}
        cache_size = 0
    end
    cache[key] = result
    cache_size = cache_size + 1

    return result
end

-- Returns the deadwood points of a hand when it is melded as well as possible.
function rules.deadwood(hand)
    return rules.analyse(hand).deadwood
end

-- Returns every card of an 11-card hand as a possible discard: a list of {card, deadwood, melds,
-- deadwood_cards} where the other fields describe the 10 cards that stay (see analyse). `forbidden` (a
-- card name or nil) is the card just taken from the discard pile, which can't be thrown back. Best first:
-- lowest deadwood, then the more valuable card (throwing the high card away is better), then by name so
-- the order is stable.
function rules.discard_options(hand, forbidden)
    local options = {}

    for index, name in ipairs(hand) do
        if name ~= forbidden then
            local rest = {}
            for other_index, other in ipairs(hand) do
                if other_index ~= index then table.insert(rest, other) end
            end

            local analysis = rules.analyse(rest)
            table.insert(options, {card = name, deadwood = analysis.deadwood, melds = analysis.melds,
                                   deadwood_cards = analysis.deadwood_cards})
        end
    end

    table.sort(options, function(a, b)
        if a.deadwood ~= b.deadwood then return a.deadwood < b.deadwood end

        local value_a, value_b = rules.get_value(a.card), rules.get_value(b.card)
        if value_a ~= value_b then return value_a > value_b end

        return a.card < b.card
    end)

    return options
end

-- Returns the knocks the rules allow with an 11-card hand: the discard options that leave at most KNOCK_MAX
-- points of deadwood, each {card, deadwood, melds, is_gin}. Best first (see discard_options). The server
-- accepts exactly these (card = the discard, melds = the claimed melds).
function rules.knock_options(hand, forbidden)
    local knocks = {}

    for _, option in ipairs(rules.discard_options(hand, forbidden)) do
        if option.deadwood <= rules.KNOCK_MAX then
            table.insert(knocks, {card = option.card, deadwood = option.deadwood, melds = option.melds,
                                  is_gin = option.deadwood == 0})
        end
    end

    return knocks
end

-- Returns the melds of the list of name lists `melds` as lists of Card objects (for the layoff checks).
local function meld_objects(meld_names)
    local objects = {}
    for _, name in ipairs(meld_names) do table.insert(objects, get_object(name)) end
    return objects
end

-- True when `card` (a name) may be laid onto `meld` (a list of names): the meld stays a valid set or run.
function rules.can_lay_off(card, meld)
    return can_extend_meld(get_object(card), meld_objects(meld))
end

-- Returns every legal layoff for the hand `hand` onto the knocker's `melds` (lists of names, as they are
-- now, with the cards laid off so far): a list of {card, meld_index, value}, the most valuable cards first.
-- The cards are looked at one by one; after a layoff the caller asks again with the new melds.
function rules.layoff_options(hand, melds)
    local options = {}

    for _, card in ipairs(hand) do
        for meld_index, meld in ipairs(melds) do
            if rules.can_lay_off(card, meld) then
                table.insert(options, {card = card, meld_index = meld_index, value = rules.get_value(card)})
            end
        end
    end

    table.sort(options, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        if a.card ~= b.card then return a.card < b.card end
        return a.meld_index < b.meld_index
    end)

    return options
end

return rules
