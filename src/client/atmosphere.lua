-- The atmosphere the player plays in (client side): "horror" (the eye, the heartbeat and the unsettling
-- effects), "standard" (a lamp and its hum, an ordinary cursor) or "unicorn" (a pink table, a unicorn that
-- rocks in the player's turn and sleeps in the opponent's, a horn instead of the mouse arrow, a neigh when
-- time runs out). It is the player's own choice (the settings screen), nobody else in the game knows it. It
-- is kept in config.atmosphere; the unsettling effects (client/horror/init.lua) are on in the horror
-- atmosphere only. Everything that looks different from atmosphere to atmosphere asks `get` here.

local config = require "config"
local server_config = require "server_config"

local atmosphere = {}

-- The atmospheres, in the order the settings screen offers them.
atmosphere.MODES = {"horror", "standard", "unicorn"}

-- Returns the current atmosphere: the one chosen (config.atmosphere), "horror" when that is not one of MODES.
function atmosphere.get()
    for _, known in ipairs(atmosphere.MODES) do
        if known == config.atmosphere then return known end
    end

    return "horror"
end

-- Chooses the atmosphere (one of MODES; anything else changes nothing). It is also what the menus go back
-- to after a game (server_config.set_own_value).
function atmosphere.set(mode)
    local is_known = false
    for _, known in ipairs(atmosphere.MODES) do
        if known == mode then is_known = true end
    end
    if not is_known then return end

    server_config.set_own_value("atmosphere", mode)
end

return atmosphere
