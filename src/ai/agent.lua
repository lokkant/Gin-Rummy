-- The contract of a computer player ("agent") and a small factory. An agent decides; it knows nothing about
-- the network or the JSON protocol: it reads the `view` that ai/tracker.lua builds (see its header) and
-- answers with INTENTIONS (plain tables). ai/driver.lua asks it at the right moments, ai/protocol.lua turns
-- the intentions into messages and ai/links/ moves them to the game. To add a player, write a module in
-- ai/agents/ that returns `new(options)` giving a table with these methods:
--
--   choose_draw(view)       our draw phase. Returns "stock" or "discard" (take the top of the pile).
--   choose_turn_end(view)   after the draw (11 cards). Returns {kind = "discard", card = name} or
--                           {kind = "knock", card = name}: a knock throws `card` away and claims the best
--                           melds of the other cards (the driver works them out); at most 10 points of
--                           deadwood must stay. The card taken from the pile this turn
--                           (view.turn.forbidden_discard) can't be thrown back.
--   choose_layoff(view)     our layoff turn as the defender (view.layoff). Returns {card = name,
--                           meld_index = n} to lay a card onto the knocker's n-th meld, or nil to finish.
--                           Asked again after every layoff, with the melds as they are then.
--
-- Optional methods (the driver checks for them):
--   wants_rematch(view)     after the match: true (the default) to play again, false to leave.
--   on_event(event, view)   every event the tracker applied (see ai/tracker.lua), with the new view.
--   on_match_start(view), on_round_start(view)   notifications.
--
-- An agent may keep its own state (a style, a random generator); `view` is read-only for it. An agent that
-- breaks the contract (an illegal move) makes the server refuse the move, answer with a correction and the
-- driver asks again, so a buggy agent can't crash the game, but it will be slow.

local agent = {}

-- The methods every agent must have.
local REQUIRED = {"choose_draw", "choose_turn_end", "choose_layoff"}
-- The methods an agent may have.
local OPTIONAL = {"wants_rematch", "on_event", "on_match_start", "on_round_start"}

-- Checks that `candidate` follows the contract. Returns true, or false and a message that says what is
-- missing.
function agent.validate(candidate)
    if type(candidate) ~= "table" then return false, "an agent must be a table" end

    for _, name in ipairs(REQUIRED) do
        if type(candidate[name]) ~= "function" then
            return false, "the agent has no " .. name .. " method"
        end
    end

    for _, name in ipairs(OPTIONAL) do
        if candidate[name] ~= nil and type(candidate[name]) ~= "function" then
            return false, "the agent's " .. name .. " is not a function"
        end
    end

    return true
end

-- Creates the agent called `name` (the module ai/agents/<name>.lua) with `options`. Raises an error when
-- there is no such agent or it breaks the contract.
function agent.create(name, options)
    local module = require("ai/agents/" .. name)
    local created = module.new(options or {})

    local ok, problem = agent.validate(created)
    if not ok then error("agent " .. name .. ": " .. problem) end

    return created
end

return agent
