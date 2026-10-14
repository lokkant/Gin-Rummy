-- The optional user file of settings (shared by config.lua and client/horror/config.lua): a file named
-- user_config.lua in the game's save directory (love.filesystem.getSaveDirectory()) may return a table with
-- any key of a settings table; its values replace the ones in the table, so the numbers can be changed
-- without rebuilding the game. (It is not called user_config.lua itself, or LOVE would read it as the file.)

local love = require "love"

local overrides = {}

-- Replaces the values of the settings table `settings` with those of the user file that have the same key
-- and the same type; a missing or broken file changes nothing.
function overrides.apply(settings)
    if not love.filesystem.getInfo("user_config.lua") then return end

    local ok, user = pcall(function()
        return love.filesystem.load("user_config.lua")()
    end)

    if ok and type(user) == "table" then
        for key, value in pairs(user) do
            if settings[key] ~= nil and type(value) == type(settings[key]) then
                settings[key] = value
            end
        end
    end
end

return overrides
