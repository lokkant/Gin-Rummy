-- Switches of the unsettling effects (client/horror/config.lua): every effect asks here whether it is on and
-- how strong it should be, so one master switch and one intensity slider control them all. The master switch
-- is the player's own choice of the atmosphere (client/atmosphere.lua, the settings screen): every player
-- picks it for themselves, two players of one game may have different ones, and the server knows nothing
-- about it.
-- Used by the client modules that implement the effects.

local horror_config = require "client/horror/config"
local atmosphere = require "client/atmosphere"

local horror = {}

-- True when the master switch is on: the player chose the horror atmosphere.
function horror.is_master_on()
    return atmosphere.get() == "horror"
end

-- True when the master switch and the effect's own switch (a key of client/horror/config.lua, e.g.
-- "watchers_enabled") are both on.
function horror.is_on(key)
    return horror.is_master_on() and horror_config[key] == true
end

-- The overall strength multiplier of the effects, 0..1.
function horror.strength()
    return math.max(0, math.min(1, horror_config.horror_intensity))
end

-- The size of a numeric setting (e.g. "deck_breathing"), scaled by the intensity; 0 when all effects are off.
function horror.amount(key)
    if not horror.is_master_on() then return 0 end
    return horror_config[key] * horror.strength()
end

-- A multiplier setting (1 = unchanged, e.g. "card_nervousness") scaled by the intensity: 1 + (value - 1) *
-- intensity; 1 when all effects are off.
function horror.multiplier(key)
    if not horror.is_master_on() then return 1 end
    return 1 + (horror_config[key] - 1) * horror.strength()
end

return horror
