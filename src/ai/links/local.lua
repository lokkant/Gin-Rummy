-- The in-process bridge between a computer player and the game: a link (the contract in ai/link.lua) that
-- sits at the server's table as a local peer, with no socket. The server and Game see an ordinary player
-- (an object that has send(self, text)); the agent's side sees receive / send / is_open / close.
-- Messages go through exactly the same checks as network packets, so a refused move is answered with a
-- correction just like for a human. Received messages are only QUEUED: Game sends from inside its own
-- methods, and a reply from inside that call would re-enter it.
-- Used by ai/session.lua (the opponent in a game) and by the tests (self-play without ENet).

local json = require "dkjson"

local LocalLink = {}

-- Creates a link that is not attached yet. `server` is the module of server.lua (or anything with the same
-- attach_local / receive_local / detach_local functions).
function LocalLink.new(server)
    local self = {}
    local inbox = {}
    local open = true

    -- The peer: what the server and the game talk to.
    local peer = {}

    -- A message (JSON text) from the game: decoded and queued; anything that is not a protocol message is
    -- dropped.
    function peer:send(text)
        if not open then return end

        local ok, message = pcall(json.decode, text)
        if ok and type(message) == "table" and type(message.type) == "string" then
            table.insert(inbox, message)
        end
    end

    -- The game ends the connection (a declined rematch, a third player turned away): the link closes.
    function peer:disconnect()
        open = false
    end

    peer.disconnect_now = peer.disconnect

    self.peer = peer

    -- Returns the oldest message from the game that was not read yet, or nil.
    function self:receive()
        return table.remove(inbox, 1)
    end

    -- Sends a message (a table) to the game. Returns false when the link is closed.
    function self:send(message)
        if not open then return false end

        server.receive_local(peer, json.encode(message))
        return true
    end

    -- True while the game keeps us at the table.
    function self:is_open()
        return open
    end

    -- Leaves the table; the game counts it as a lost connection. Safe to call twice.
    function self:close()
        if not open then return end

        open = false
        server.detach_local(peer)
    end

    return self
end

-- Creates a link and seats it at the running `server` at once. Returns the link, or nil when the server is
-- not running.
function LocalLink.attach(server)
    local link = LocalLink.new(server)

    if not server.attach_local(link.peer) then return nil end

    return link
end

return LocalLink
