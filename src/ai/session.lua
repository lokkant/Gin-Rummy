-- The computer opponent of the running game: seats an agent at the server's table through the in-process
-- bridge (ai/links/local.lua) and keeps its driver (ai/driver.lua) going. There is at most one. The server
-- must be running (Server.start or Server.start_local) before start(). main.lua calls update() every frame
-- and stop() on quit; the scenes call stop() when they close the server.

local server = require "server"
local agent_module = require "ai/agent"
local LocalLink = require "ai/links/local"
local Driver = require "ai/driver"

local session = {}

-- The computer players by strength (config.ai_level is the number: 1 = simple, 2 = medium, 3 = strong).
session.LEVELS = {"easy", "medium", "strong"}

-- Returns the name of the agent for a level number (a number outside 1..3 is moved into the range).
function session.level_name(level)
    local index = math.max(1, math.min(#session.LEVELS, math.floor(level or 2)))
    return session.LEVELS[index]
end

-- The link and the driver of the running opponent (nil while there is none).
local link
local driver

-- Seats the agent `agent_name` (a module of ai/agents/) at the table. options go to the agent and the
-- driver (see Driver.new). Returns true, or false and a message when the server is not running or the agent
-- can't be made. A running opponent is replaced.
function session.start(agent_name, options)
    session.stop()

    local ok, created = pcall(agent_module.create, agent_name, options)
    if not ok then return false, tostring(created) end

    local new_link = LocalLink.attach(server)
    if new_link == nil then return false, "the server is not running" end

    link = new_link
    driver = Driver.new(link, created, options)
    return true
end

-- Per frame (dt in seconds): lets the opponent read the game's messages and move. Stops by itself once the
-- game has closed its link.
function session.update(dt)
    if driver == nil then return end

    driver:update(dt)
    if driver.finished then session.stop() end
end

-- Takes the opponent away from the table (the game sees a lost connection); safe to call when there is none.
function session.stop()
    if link ~= nil then link:close() end

    link = nil
    driver = nil
end

-- True while a computer opponent is seated.
function session.is_running()
    return driver ~= nil
end

return session
