-- The evaluations behind the computer players of ai/agents/ (medium and strong; the simple one hardly uses
-- them): how promising are the cards that are not in a meld, how much does a card help the opponent, when is
-- a knock a good idea, what is a draw worth. Plain functions of the tracker's `view` (ai/tracker.lua) and of
-- card names, built on ai/rules.lua; nothing here talks to the game. They are cheap on purpose: the heavy
-- meld search (rules.analyse) only runs on real hands of 10-11 cards and is cached, the rest is counting.

local rules = require "ai/rules"

local heuristics = {}

local RANK_INDEX = {A = 1, ["2"] = 2, ["3"] = 3, ["4"] = 4, ["5"] = 5, ["6"] = 6, ["7"] = 7, ["8"] = 8,
                    ["9"] = 9, ["10"] = 10, J = 11, Q = 12, K = 13}

-- Returns the position of a card in its suit's run (ace 1 ... king 13; the ace is low).
function heuristics.rank_index(name)
    return RANK_INDEX[rules.get_rank(name)]
end

-- Counts the unseen cards by rank and by suit and rank: returns (by_rank, by_card) where by_rank[index] is
-- how many cards of that rank are unseen and by_card[suit][index] is true for an unseen card; the third
-- value is the number of unseen cards.
local function count_unseen(unseen)
    local by_rank, by_card, total = {}, {}, 0

    for index = 1, 13 do by_rank[index] = 0 end

    for name in pairs(unseen) do
        local index, suit = heuristics.rank_index(name), rules.get_suit(name)
        by_rank[index] = by_rank[index] + 1
        by_card[suit] = by_card[suit] or {}
        by_card[suit][index] = true
        total = total + 1
    end

    return by_rank, by_card, total
end

-- How many unseen cards of `suit` have a rank among `indexes` (a list; ranks outside 1..13 are ignored).
local function count_cards(by_card, suit, indexes)
    local count = 0
    local suit_cards = by_card[suit]
    if suit_cards == nil then return 0 end

    for _, index in ipairs(indexes) do
        if index >= 1 and index <= 13 and suit_cards[index] then count = count + 1 end
    end

    return count
end

-- Returns how promising the cards `cards` (names of the cards that are in no meld) are: for every pair that
-- could grow into a meld - two of a rank, two of a suit next to each other or with a gap of one - the chance
-- that the card that completes it is among the unseen cards (outs divided by the number of unseen cards)
-- times the points that would be melded. A bigger sum is a better hand. `unseen` is the view's set of cards
-- that may still come.
function heuristics.potential(cards, unseen)
    local by_rank, by_card, total = count_unseen(unseen)
    if total == 0 then return 0 end

    local sum = 0

    for i = 1, #cards - 1 do
        for j = i + 1, #cards do
            local a, b = cards[i], cards[j]
            local rank_a, rank_b = heuristics.rank_index(a), heuristics.rank_index(b)
            local outs

            if rank_a == rank_b then
                -- a pair of one rank becomes a set with a third (or fourth) card of that rank
                outs = by_rank[rank_a]
            elseif rules.get_suit(a) == rules.get_suit(b) then
                local suit = rules.get_suit(a)
                local low, high = math.min(rank_a, rank_b), math.max(rank_a, rank_b)

                if high - low == 1 then
                    outs = count_cards(by_card, suit, {low - 1, high + 1})
                elseif high - low == 2 then
                    outs = count_cards(by_card, suit, {low + 1})
                end
            end

            if outs ~= nil and outs > 0 then
                sum = sum + outs / total * (rules.get_value(a) + rules.get_value(b))
            end
        end
    end

    return sum
end

-- Returns how much the opponent could use `card` if we threw it away (0 = not at all). They hold the cards
-- they took from the pile (view.opponent.known) for sure: a card of the same rank, or next to one in the same
-- suit, is dangerous. A card like the ones they refused earlier (view.opponent.passed_on) is a little safer.
function heuristics.danger(card, view)
    local rank, suit = heuristics.rank_index(card), rules.get_suit(card)
    local danger = 0

    for _, other in ipairs(view.opponent.known) do
        local other_rank = heuristics.rank_index(other)

        if other_rank == rank then
            danger = danger + 2
        elseif rules.get_suit(other) == suit then
            local gap = math.abs(other_rank - rank)
            if gap == 1 then danger = danger + 2 elseif gap == 2 then danger = danger + 1 end
        end
    end

    for _, other in ipairs(view.opponent.passed_on) do
        local other_rank = heuristics.rank_index(other)

        if other_rank == rank or (rules.get_suit(other) == suit and math.abs(other_rank - rank) <= 1) then
            danger = danger - 1
        end
    end

    return math.max(0, danger)
end

-- Returns the deadwood a hand of 11 cards (a drawn card added) is left with after its best discard: the
-- deadwood of the hand minus the most valuable loose card (every card is in a meld: nothing is left). The
-- best discard is estimated, not searched: it is exact unless breaking a meld would pay.
local function deadwood_after_discard(hand)
    local analysis = rules.analyse(hand)
    if #analysis.deadwood_cards == 0 then return 0 end

    local worst = 0
    for _, name in ipairs(analysis.deadwood_cards) do
        worst = math.max(worst, rules.get_value(name))
    end

    return analysis.deadwood - worst
end

-- Returns the names of the cards that may still come (the view's unseen set) as a sorted list.
function heuristics.unseen_list(view)
    local names = {}
    for name in pairs(view.table.unseen) do table.insert(names, name) end
    table.sort(names)
    return names
end

-- Returns the deadwood we can expect to be left with after drawing one more card and discarding the worst
-- loose card, from the hand `hand` (10 cards): the average over every card of `unseen_names` (a list). A low
-- value means a hand that is close to done. With no unseen card it is the deadwood of the hand itself.
function heuristics.expected_deadwood(hand, unseen_names)
    if #unseen_names == 0 then return rules.deadwood(hand) end

    local total = 0

    for _, drawn in ipairs(unseen_names) do
        local with_drawn = {drawn}
        for _, name in ipairs(hand) do table.insert(with_drawn, name) end
        total = total + deadwood_after_discard(with_drawn)
    end

    return total / #unseen_names
end

-- Returns the score of a discard option of an 11-card hand: a high score is a good discard. `option` is an
-- entry of rules.discard_options. The score is minus the deadwood that is left, plus
-- params.potential_weight times the promise of the remaining loose cards (see potential; less and less as
-- the stock runs out, because few draws are left), minus params.danger_weight times how much the opponent
-- could use the card.
function heuristics.score_discard(option, view, params)
    local stage = math.min(1, view.table.stock_count / 20)
    local promise = heuristics.potential(option.deadwood_cards, view.table.unseen)
    local danger = heuristics.danger(option.card, view)

    return -option.deadwood + params.potential_weight * stage * promise - params.danger_weight * danger
end

-- Returns the discard options of the hand `hand` (11 cards) best first by score_discard, each with its score
-- added (field `score`). `forbidden` is the card that can't be thrown back.
function heuristics.rank_discards(hand, view, forbidden, params)
    local options = rules.discard_options(hand, forbidden)

    for _, option in ipairs(options) do
        option.score = heuristics.score_discard(option, view, params)
    end

    table.sort(options, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.card < b.card
    end)

    return options
end

-- Returns the score of the hand we hold now (10 cards): minus its deadwood plus the weighted promise of its
-- loose cards, the same scale as score_discard.
function heuristics.score_hand(view, params)
    local analysis = rules.analyse(view.me.hand)
    local stage = math.min(1, view.table.stock_count / 20)

    local promise = heuristics.potential(analysis.deadwood_cards, view.table.unseen)

    return -analysis.deadwood + params.potential_weight * stage * promise
end

-- Returns a copy of the hand with `card` added.
local function with_card(hand, card)
    local copy = {}
    for i, name in ipairs(hand) do copy[i] = name end
    table.insert(copy, card)
    return copy
end

-- Returns the best score we could reach by taking the top of the pile (and then discarding), or nil when the
-- pile is empty; also the discard option that gives it.
function heuristics.score_taking_pile(view, params)
    local top = view.table.top
    if top == nil then return nil end

    local best = heuristics.rank_discards(with_card(view.me.hand, top), view, top, params)[1]
    return best.score, best
end

-- Decides whether a knock is a good idea: `option` is an entry of rules.knock_options, `table` a list of
-- {deadwood, stock} limits: the knock is made when for one of them the deadwood is at most `deadwood` and
-- the stock holds at most `stock` cards. Gin (no deadwood) is always knocked. A high knock early is a
-- gamble (the opponent may end with less deadwood and undercut), so the limits allow it only later: for
-- example {{3, 99}, {6, 18}, {10, 8}} knocks at 3 points at any time, at 6 once the stock is under 19
-- cards and at 10 once it is under 9.
function heuristics.knock_ok(option, view, limits)
    if option.deadwood == 0 then return true end

    for _, limit in ipairs(limits) do
        if option.deadwood <= limit[1] and view.table.stock_count <= limit[2] then return true end
    end

    return false
end

-- Returns the best layoff for the defender: the legal one (rules.layoff_options) that lowers the deadwood of
-- the remaining hand most, as {card, meld_index, gain}; nil when none lowers it. A card that is part of one
-- of our own melds may cost more than it saves, which is why the hand is melded again without it.
function heuristics.best_layoff(view)
    local hand = view.layoff.hand
    local before = rules.deadwood(hand)
    local best

    for _, option in ipairs(rules.layoff_options(hand, view.layoff.melds)) do
        local rest = {}
        for _, name in ipairs(hand) do
            if name ~= option.card then table.insert(rest, name) end
        end

        local gain = before - rules.deadwood(rest)
        if gain > 0 and (best == nil or gain > best.gain) then
            best = {card = option.card, meld_index = option.meld_index, gain = gain}
        end
    end

    return best
end

return heuristics
