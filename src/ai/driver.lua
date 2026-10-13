-- Runs a computer player: it connects a link (ai/link.lua), the protocol adapter (ai/protocol.lua), the
-- tracker (ai/tracker.lua) and an agent (ai/agent.lua). Every update it reads the game's messages, turns
-- them into events for the tracker, and when it is the agent's turn to decide it asks the agent (after a
-- "thinking" pause, so the opponent sees a player and not an instant machine) and sends the answer.
-- The driver never blocks and works the same for every link. A bad answer of the agent (an error, an illegal
-- move) is replaced by a legal one, so the game never stalls because of the agent.
-- Used by ai/session.lua (a computer opponent inside the game) and by the self-play tests.

local config = require "config"
local protocol = require "ai/protocol"
local tracker_module = require "ai/tracker"
local rules = require "ai/rules"

local Driver = {}

-- Share of the turn timer's "eye starts to turn red" limit that one thinking pause may use at most, so that a
-- draw and a discard together stay well inside the limit and the computer never gets near a timeout.
local MAX_THINK_SHARE = 0.35
-- Pauses (seconds) before the first layoff step, between two layoffs, before the end of the layoff and
-- before the answer to the rematch question. The first one is long: both players change to the layoff screen
-- with a wipe that takes a second, and the player who knocked needs time to look at the opened cards before
-- anything moves (or before the screen is left when nothing is laid off). The last card laid is followed by
-- a pause as well, so that the result of the layoff can be seen before the round is scored. When there is
-- nothing to lay off at all the screen stays even longer (NO_LAYOFF_PAUSE_*, after the first pause): the
-- player is looking at the opened cards and the bot has nothing to show for it.
local FIRST_LAYOFF_PAUSE_MIN = 4.0
local FIRST_LAYOFF_PAUSE_MAX = 5.0
local NO_LAYOFF_PAUSE_MIN = 3.0
local NO_LAYOFF_PAUSE_MAX = 4.0
local LAYOFF_PAUSE_MIN = 1.2
local LAYOFF_PAUSE_MAX = 2.0
local FINISH_LAYOFF_PAUSE_MIN = 2.0
local FINISH_LAYOFF_PAUSE_MAX = 3.0
local REMATCH_PAUSE_MIN = 1.0
local REMATCH_PAUSE_MAX = 2.0
-- Most steps one update may take in instant mode (a guard against a loop that never settles).
local MAX_INSTANT_STEPS = 2000

-- Creates a driver. `link` follows ai/link.lua, `agent` follows ai/agent.lua. options (all optional): instant
-- = true skips all pauses (self-play and tests); think_min / think_max override config.ai_think_min /
-- ai_think_max; random = a function returning a number in [0, 1) (default love.math.random).
function Driver.new(link, agent, options)
    options = options or {}

    local self = {}

    self.link = link
    self.agent = agent
    self.tracker = tracker_module.new()
    self.finished = false

    -- Time since the start (seconds, summed from update's dt) and the decision that waits for its moment:
    -- {kind = "draw" | "turn_end" | "first_layoff" | "layoff" | "finish_layoff" | "no_layoff" | "rematch",
    -- at = time}.
    local time = 0
    local pending

    local random = options.random or love.math.random

    -- Returns a number between low and high.
    local function between(low, high)
        return low + random() * (high - low)
    end

    -- Returns the pause before a decision of this kind: none in instant mode, otherwise a random "thinking"
    -- time, kept short enough for the turn timer's limits.
    local function get_pause(kind)
        if options.instant then return 0 end

        if kind == "first_layoff" then return between(FIRST_LAYOFF_PAUSE_MIN, FIRST_LAYOFF_PAUSE_MAX) end
        if kind == "layoff" then return between(LAYOFF_PAUSE_MIN, LAYOFF_PAUSE_MAX) end
        if kind == "finish_layoff" then return between(FINISH_LAYOFF_PAUSE_MIN, FINISH_LAYOFF_PAUSE_MAX) end
        if kind == "no_layoff" then return between(NO_LAYOFF_PAUSE_MIN, NO_LAYOFF_PAUSE_MAX) end
        if kind == "rematch" then return between(REMATCH_PAUSE_MIN, REMATCH_PAUSE_MAX) end

        local pause_min = options.think_min or config.ai_think_min
        local pause_max = options.think_max or config.ai_think_max
        local pause = between(pause_min, pause_max)
        local limits = self.tracker.view.turn.limits

        if limits and limits.fade_start then
            pause = math.min(pause, limits.fade_start * MAX_THINK_SHARE)
        end

        return pause
    end

    -- Plans a decision of this kind ("draw", "turn_end", "first_layoff", "layoff", "finish_layoff",
    -- "no_layoff", "rematch") after its pause (replacing any plan that was waiting).
    local function schedule(kind)
        pending = {kind = kind, at = time + get_pause(kind)}
    end

    -- Calls the optional method `name` of the agent with the arguments, protected against its errors.
    local function notify(name, ...)
        local method = self.agent[name]
        if method == nil then return end

        local ok, err = pcall(method, self.agent, ...)
        if not ok then print("AI agent error in " .. name .. ":", err) end
    end

    -- Sends an action: the message goes to the link and the changes it makes to our own view are applied at
    -- once (see protocol.local_events).
    local function perform(action)
        local view = self.tracker.view
        local events = protocol.local_events(action, view)

        self.link:send(protocol.to_message(action))

        for _, event in ipairs(events) do
            self.tracker:apply(event)
        end
    end

    -- True when `card` is in the list.
    local function contains(list, card)
        for _, item in ipairs(list) do
            if item == card then return true end
        end
        return false
    end

    -- The draw decision: asks the agent, takes a legal answer, sends it. A draw from the pile is answered
    -- by nothing from the server, so the discard decision is planned at once; a stock draw continues when
    -- the card arrives (see after_event).
    local function decide_draw()
        local view = self.tracker.view
        if view.turn.phase ~= "draw" then return end

        local ok, choice = pcall(self.agent.choose_draw, self.agent, view)
        if not ok then
            print("AI agent error in choose_draw:", choice)
            choice = nil
        end

        if choice ~= "discard" or view.table.top == nil then choice = "stock" end

        perform({kind = "draw", from = choice})

        if choice == "discard" then schedule("turn_end") end
    end

    -- Returns a legal discard for the current hand: the one that leaves the least deadwood.
    local function fallback_discard(view)
        local options_list = rules.discard_options(view.me.hand, view.turn.forbidden_discard)
        return {kind = "discard", card = options_list[1].card}
    end

    -- Returns the answer of choose_turn_end in the form that is sent, or nil when it can't be sent: the card
    -- must be in the hand and not the one taken from the pile, and a knock must be allowed with that discard
    -- (at most 10 deadwood left). A knock claims the best melds of the remaining cards: that leaves the least
    -- deadwood, so the agent does not have to name them.
    local function make_legal_turn_end(view, answer)
        if type(answer) ~= "table" or type(answer.card) ~= "string" then return nil end
        if not contains(view.me.hand, answer.card) or answer.card == view.turn.forbidden_discard then
            return nil
        end
        if answer.kind == "discard" then return {kind = "discard", card = answer.card} end
        if answer.kind ~= "knock" then return nil end

        for _, option in ipairs(rules.knock_options(view.me.hand, view.turn.forbidden_discard)) do
            if option.card == answer.card then
                return {kind = "knock", card = answer.card, melds = option.melds}
            end
        end

        return nil
    end

    -- The end of our turn: asks the agent for a discard or a knock, replaces an illegal answer, sends it.
    local function decide_turn_end()
        local view = self.tracker.view
        if view.turn.phase ~= "discard" then return end

        local ok, answer = pcall(self.agent.choose_turn_end, self.agent, view)
        if not ok then
            print("AI agent error in choose_turn_end:", answer)
            answer = nil
        end

        perform(make_legal_turn_end(view, answer) or fallback_discard(view))
    end

    -- A layoff step of the defender: asks the agent for a card to lay off or the end; sends the card and
    -- plans the next step. A layoff the rules do not allow counts as "finish". `after_layoff` is true when a
    -- card was laid off before this step: the end is then announced only after one more pause (see
    -- FINISH_LAYOFF_PAUSE_MIN); when nothing at all can be laid off the end waits for the longer
    -- NO_LAYOFF_PAUSE_MIN.. after the first pause.
    local function decide_layoff(after_layoff)
        local view = self.tracker.view
        local layoff = view.layoff
        if view.turn.phase ~= "layoff" or layoff == nil or layoff.role ~= "defender" then return end

        local ok, answer = pcall(self.agent.choose_layoff, self.agent, view)
        if not ok then
            print("AI agent error in choose_layoff:", answer)
            answer = nil
        end

        local is_legal = type(answer) == "table" and contains(layoff.hand, answer.card) and
                         layoff.melds[answer.meld_index] ~= nil and
                         rules.can_lay_off(answer.card, layoff.melds[answer.meld_index])

        if is_legal then
            perform({kind = "layoff", card = answer.card, meld_index = answer.meld_index})
            schedule("layoff")
        elseif after_layoff then
            schedule("finish_layoff")
        else
            schedule("no_layoff")
        end
    end

    -- The end of the layoff, after the pause that follows the last card laid off.
    local function decide_finish_layoff()
        local view = self.tracker.view
        local layoff = view.layoff
        if view.turn.phase ~= "layoff" or layoff == nil or layoff.role ~= "defender" then return end

        perform({kind = "finish_layoff"})
    end

    -- The answer to "play again?": the agent's wish (yes by default).
    local function decide_rematch()
        local view = self.tracker.view
        if not view.match.over or view.match.opponent_left then return end

        local answer = true
        if self.agent.wants_rematch then
            local ok, wanted = pcall(self.agent.wants_rematch, self.agent, view)
            if ok then answer = wanted ~= false end
        end

        perform({kind = "rematch", answer = answer})

        -- the server frees the seat of a player who says no; leaving as well ends this driver
        if not answer then self.link:close() end
    end

    local deciders = {
        draw = decide_draw,
        turn_end = decide_turn_end,
        first_layoff = function() decide_layoff(false) end,
        layoff = function() decide_layoff(true) end,
        finish_layoff = decide_finish_layoff,
        no_layoff = decide_finish_layoff,
        rematch = decide_rematch
    }

    -- Reacts to an event that was just applied: plans the next decision.
    local function after_event(event)
        local view = self.tracker.view
        local kind = event.type

        if kind == "match_started" then
            pending = nil
            notify("on_match_start", view)
            notify("on_round_start", view)
        elseif kind == "round_started" then
            pending = nil
            notify("on_round_start", view)
        elseif kind == "turn_started" then
            -- Tells the server the turn was seen, so that its clock for this turn starts.
            perform({kind = "turn_started"})
            schedule("draw")
        elseif kind == "we_drew" and event.from == "stock" then
            schedule("turn_end")
        elseif kind == "layoff_started" or kind == "layoff_correction" then
            if event.role == "defender" then schedule("first_layoff") else pending = nil end
        elseif kind == "round_result" then
            pending = nil
        elseif kind == "match_over" then
            pending = nil
            if event.opponent_left then
                -- nobody to play with any more: leave the table
                self.link:close()
            else
                schedule("rematch")
            end
        elseif kind == "correction" then
            -- The server refused something we did: whatever we planned is stale, plan again from the real
            -- table.
            pending = nil
            if view.turn.phase == "draw" then
                schedule("draw")
            elseif view.turn.phase == "discard" then
                schedule("turn_end")
            end
        end
    end

    -- Takes one message from the link and handles it: events to the tracker, hooks of the agent, planning.
    -- Returns true when there was a message.
    local function handle_next_message()
        local message = self.link:receive()
        if message == nil then return false end

        for _, event in ipairs(protocol.to_events(message, self.tracker.view)) do
            self.tracker:apply(event)
            notify("on_event", event, self.tracker.view)
            after_event(event)
        end

        return true
    end

    -- Runs the planned decision when its time has come. Returns true when one ran.
    local function run_pending()
        if pending == nil or time < pending.at then return false end

        local decision = pending
        pending = nil
        deciders[decision.kind]()

        return true
    end

    -- Per frame (dt in seconds): reads everything the game sent and makes the decisions that are due. In
    -- instant mode it keeps going until nothing is left to do. Once the link is closed and all its messages
    -- are read, `finished` becomes true.
    function self:update(dt)
        time = time + dt

        local steps = 0
        repeat
            local did_something = false

            while handle_next_message() do did_something = true end
            if run_pending() then did_something = true end

            steps = steps + 1
        until not (options.instant and did_something) or steps >= MAX_INSTANT_STEPS

        if not self.link:is_open() and pending == nil then
            self.finished = true
        end
    end

    return self
end

return Driver
