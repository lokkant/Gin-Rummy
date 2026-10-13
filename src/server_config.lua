-- The host's own settings versus the ones of a game being hosted (client side). The shared settings table
-- (config.lua, with the player's user_config.lua and the choices of the settings screen) is also what the
-- game server reads when this program hosts a game. The host screen changes a few of its numbers for the
-- game it starts (apply); before a server is created and in the menus the host's own values are put back
-- (reset), so the settings of an earlier game never stay behind. A choice of the settings screen is the
-- player's own and survives that (set_own_value). Used by the host screen, the menus and client/settings.lua.

local config = require "config"

local server_config = {}

-- The settings as they were when this module was loaded (config.lua with the player's user_config.lua),
-- changed by set_own_value; reset() brings them back.
local base = {}
for key, value in pairs(config) do
    base[key] = value
end

-- Changes one setting of the player's own (the settings screen): it is set now and it is also what reset()
-- puts back later, so hosting a game does not undo it.
function server_config.set_own_value(key, value)
    base[key] = value
    config[key] = value
end

-- Puts the host's own settings back (the ones from before any game was set up).
function server_config.reset()
    for key, value in pairs(base) do
        config[key] = value
    end
end

-- Sets the given settings (a table key -> value) in the shared config table for the game about to start.
function server_config.apply(values)
    for key, value in pairs(values) do
        config[key] = value
    end
end

return server_config
