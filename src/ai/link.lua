-- The contract of a transport ("link") between a computer player and the game, and its check. The driver
-- (ai/driver.lua) talks to a link and nothing else, so the same agent can sit at the table through an
-- in-process peer (ai/links/local.lua) today and through a network connection or a direct call into the game
-- tomorrow. A link carries decoded protocol messages (tables with a string `type`, documented at the top of
-- server.lua); it never blocks. A link has these methods (called with a colon: link:receive()):
--
--   receive()           Returns the oldest message the game sent that was not read yet, or nil.
--   send(message)       Sends a message to the game. Returns true when it was handed over, false when the
--                       link is closed.
--   is_open()           True while the link works; false once the game closed it or close() was called.
--   close()             Leaves the table (the game counts it as a disconnect). Safe to call twice.

local link = {}

-- The methods a link must have.
local REQUIRED = {"receive", "send", "is_open", "close"}

-- Checks that `candidate` follows the contract. Returns true, or false and a message.
function link.validate(candidate)
    if type(candidate) ~= "table" then return false, "a link must be a table" end

    for _, name in ipairs(REQUIRED) do
        if type(candidate[name]) ~= "function" then
            return false, "the link has no " .. name .. " method"
        end
    end

    return true
end

return link
