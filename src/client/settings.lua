-- The player's own settings (client side): the list of what can be changed on the settings screen (ROWS),
-- applying and remembering the choices. They are kept between runs in the file "settings.json" of the save
-- directory (written after every change, read once at startup by load). They are the player's own picture and
-- sound only; the rules and the timers belong to the host (scenes/host_setup.lua). A row is {id, label, kind,
-- get, set} with kind "toggle" (a boolean), "choice" (one of `choices`, a list of strings) or "slider" (a
-- number from `min` to `max` in steps of `step`), and optionally is_available (a function: false while the
-- setting has no meaning, for example the atmosphere's settings outside the horror mode; the screen shows
-- such a row dimmed and does not let it be changed); a section header is {title}. The screen that shows them
-- is client/settings_panel.lua.

local love = require "love"
local json = require "dkjson"
local config = require "config"
local server_config = require "server_config"
local crt = require "client/crt"
local shadows = require "client/shadows"
local cursor = require "client/cursor"
local atmosphere = require "client/atmosphere"
local ambience = require "client/horror/ambience"
local hum = require "client/standard/hum"
local background = require "client/background"
local horror_config = require "client/horror/config"
local neigh = require "client/unicorn/neigh"
local sounds = require "client/sounds"

local settings = {}

-- The file in the save directory.
local FILE = "settings.json"

-- Makes the row of a boolean setting that lives in config.lua: it is changed there (and remembered as the
-- player's own value, so that hosting a game with a server file does not take it back, see
-- server_config.set_own_value).
local function config_toggle(key, label)
    return {
        id = key, label = label, kind = "toggle",
        get = function() return config[key] end,
        set = function(value) server_config.set_own_value(key, value) end
    }
end

-- Makes the row of a number setting of config.lua between min and max.
local function config_slider(key, label, min, max, step)
    return {
        id = key, label = label, kind = "slider", min = min, max = max, step = step,
        get = function() return config[key] end,
        set = function(value) server_config.set_own_value(key, value) end
    }
end

-- Every setting in the order the settings screen shows it.
settings.ROWS = {
    {title = "Screen"},
    {
        id = "fullscreen", label = "Fullscreen", kind = "toggle",
        get = function() return love.window.getFullscreen() end,
        set = function(value) love.window.setFullscreen(value) end
    },
    {
        id = "tv_effect", label = "Old television effect", kind = "toggle",
        get = function() return crt.enabled end,
        set = function(value) crt.enabled = value end
    },
    {
        id = "card_shadows", label = "Card shadows", kind = "toggle",
        get = function() return shadows.enabled end,
        set = function(value) shadows.enabled = value end
    },
    {
        id = "cursor_style", label = "Mouse cursor", kind = "choice", choices = {"themed", "standard"},
        get = function() return cursor.is_themed and "themed" or "standard" end,
        set = function(value) cursor.is_themed = value == "themed" end
    },

    {title = "Sound"},
    {
        id = "sound_mode", label = "Sounds", kind = "choice", choices = {"all", "essential", "off"},
        get = function() return sounds.get_mode() end,
        set = function(value) sounds.set_mode(value) end
    },
    config_slider("sound_volume", "Volume", 0, 1, 0.05),
    config_slider("opponent_card_volume", "Opponent's cards", 0, 1, 0.05),
    config_slider("failure_volume", "Invalid move sound", 0, 1, 0.05),
    {
        id = "hover_volume", label = "Card hover", kind = "slider", min = 0, max = 0.5, step = 0.01,
        get = function() return sounds.hover_volume end,
        set = function(value) sounds.hover_volume = value end
    },
    {
        id = "select_volume", label = "Card pick", kind = "slider", min = 0, max = 0.5, step = 0.01,
        get = function() return sounds.select_volume end,
        set = function(value) sounds.select_volume = value end
    },
    {
        id = "background_volume", label = "Background music", kind = "slider", min = 0, max = 1, step = 0.05,
        is_available = function() return atmosphere.get() ~= "horror" end,
        get = function() return background.volume end,
        set = function(value) background.volume = value end
    },
    {
        id = "crack_volume", label = "Breaking glass", kind = "slider", min = 0, max = 1, step = 0.05,
        get = function() return sounds.crack_volume end,
        set = function(value) sounds.crack_volume = value end
    },

    {title = "Atmosphere"},
    {
        -- The horror atmosphere has every unsettling effect of config.lua on (the eye, the heartbeat, ...);
        -- the standard one has none of them (a lamp instead of the eye, its hum instead of the heartbeat);
        -- the unicorn one has a pink table, a unicorn and a horn (see client/atmosphere.lua).
        id = "atmosphere", label = "Atmosphere", kind = "choice", choices = atmosphere.MODES,
        get = function() return atmosphere.get() end,
        set = function(value) atmosphere.set(value) end
    },
    {
        id = "heartbeat_volume", label = "Heartbeat", kind = "slider", min = 0, max = 1, step = 0.05,
        is_available = function() return atmosphere.get() == "horror" end,
        get = function() return ambience.heartbeat_volume end,
        set = function(value) ambience.heartbeat_volume = value end
    },
    {
        id = "ambient_volume", label = "Background hum", kind = "slider", min = 0, max = 0.3, step = 0.01,
        is_available = function() return atmosphere.get() == "horror" end,
        get = function() return horror_config.ambient_volume end,
        set = function(value) horror_config.ambient_volume = value end
    },
    {
        id = "lamp_hum_volume", label = "Hum of the lamp", kind = "slider", min = 0, max = 1, step = 0.05,
        is_available = function() return atmosphere.get() == "standard" end,
        get = function() return hum.volume end,
        set = function(value) hum.volume = value end
    },
    {
        id = "neigh_volume", label = "Neigh of the unicorn", kind = "slider", min = 0, max = 1, step = 0.05,
        is_available = function() return atmosphere.get() == "unicorn" end,
        get = function() return neigh.volume end,
        set = function(value) neigh.volume = value end
    }
}

-- The value every setting has before the player changes anything (the window, the effects and the sound as
-- they are when this module is loaded), kept in row.default.
for _, row in ipairs(settings.ROWS) do
    if row.id then row.default = row.get() end
end

-- True when the row can be changed now (it has no is_available, or that says yes).
function settings.is_available(row)
    return row.is_available == nil or row.is_available()
end

-- Returns the row with this id, or nil.
function settings.find_row(id)
    for _, row in ipairs(settings.ROWS) do
        if row.id == id then return row end
    end
    return nil
end

-- Returns `value` if it suits the row (a boolean for a toggle, one of the choices, a number for a slider
-- cut to the limits and rounded to the step), else nil.
local function clean_value(row, value)
    if row.kind == "toggle" then
        if type(value) == "boolean" then return value end
        return nil
    elseif row.kind == "choice" then
        for _, choice in ipairs(row.choices) do
            if value == choice then return value end
        end
        return nil
    end

    if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
        return nil
    end

    value = math.floor(value / row.step + 0.5) * row.step
    value = math.max(row.min, math.min(row.max, value))

    -- 0.05 * 3 is not exactly 0.15: keep the numbers short
    return tonumber(string.format("%.4f", value))
end

-- Writes the current value of every setting to the file. A problem is only printed: losing a setting is
-- not worth stopping the game for.
function settings.save()
    local values = {}

    for _, row in ipairs(settings.ROWS) do
        if row.id then values[row.id] = row.get() end
    end

    local ok, problem = love.filesystem.write(FILE, json.encode(values, {indent = true}))
    if not ok then print("Could not save the settings:", problem) end
end

-- Sets a setting to `value` (cleaned first; an unusable value changes nothing), applies it at once and
-- remembers it in the file unless `skip_save` (a slider that is still being dragged saves when released).
-- Returns the value that is now set, or nil when it was refused.
function settings.set(row, value, skip_save)
    if not settings.is_available(row) then return nil end

    local cleaned = clean_value(row, value)
    if cleaned == nil then return nil end

    row.set(cleaned)
    if not skip_save then settings.save() end

    return cleaned
end

-- Puts every setting back to its default (row.default) and saves them.
function settings.reset_to_defaults()
    for _, row in ipairs(settings.ROWS) do
        if row.id and row.get() ~= row.default then row.set(row.default) end
    end

    settings.save()
end

-- Reads the file (if there is one) and applies every usable value in it; unknown names and unusable values
-- are skipped, a broken file is ignored. Called once at startup.
function settings.load()
    local text = love.filesystem.getInfo(FILE) and love.filesystem.read(FILE)
    if not text then return end

    local values = json.decode(text)
    if type(values) ~= "table" then return end

    for _, row in ipairs(settings.ROWS) do
        if row.id then
            local cleaned = clean_value(row, values[row.id])

            -- the window already is what it should be: do not flash it
            if cleaned ~= nil and cleaned ~= row.get() then row.set(cleaned) end
        end
    end
end

return settings
