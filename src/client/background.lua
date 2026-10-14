-- The background music of the atmospheres that have one (client side): the standard and the unicorn one each
-- have a recording that plays over and over everywhere - in the menus, at the table and in the layoff
-- scene, and while the game is paused. The recording is made ready to loop without a click (the end is
-- faded into the beginning), fades in and out when the atmosphere changes or the sound mode does not allow
-- music (only the mode "all" does), and its volume is the player's own (background.volume, the settings
-- screen) times config.sound_volume. The horror atmosphere has no music of its own (its sounds are in
-- client/horror/ambience.lua). Updated every frame by main.lua.

local love = require "love"
local config = require "config"
local atmosphere = require "client/atmosphere"
local sounds = require "client/sounds"

local background = {}

-- The recording of each atmosphere (a missing file means silence there): file, and gain (a share of the full
-- volume; recordings differ in loudness).
local TRACKS = {
    standard = {file = "assets/sounds/standard_background.mp3", gain = 0.5},
    unicorn = {file = "assets/sounds/unicorn_backgorund.mp3", gain = 0.5}
}

-- Seconds of the end of a recording that are faded into its beginning to make the loop (it is as much
-- shorter than the recording), and how fast the music fades in and out (the share of the full volume per
-- second).
local LOOP_FADE = 1.5
local FADE_SPEED = 1.0

-- The player's own volume of the music (0..1, a share of config.sound_volume); the settings screen changes
-- it.
background.volume = 0.5

-- How loud each atmosphere's music is now, 0..1 (0 = not playing); for tests.
background.levels = {standard = 0, unicorn = 0}

-- How many times the music has been started since the program began (like sounds.plays; the kind is
-- "background" and only the sound mode "all" allows it).
sounds.plays.background = 0

-- The made sources by atmosphere ({source} or false when there is no recording or it could not be read).
local made = {}

-- Returns the looping data of a recording: SoundData whose end is the beginning faded in over the tail of the
-- clip, so the loop runs on without a jump. Needs 16-bit samples; raises an error otherwise.
local function make_looping_data(file)
    local ffi = require "ffi"
    local data = love.sound.newSoundData(file)
    local rate, channels, count = data:getSampleRate(), data:getChannelCount(), data:getSampleCount()
    local fade = math.min(math.floor(LOOP_FADE * rate), math.floor(count / 3))
    local length = count - fade

    if data:getBitDepth() ~= 16 then error("only 16-bit recordings can be looped") end

    local loop = love.sound.newSoundData(length, rate, 16, channels)
    local from = ffi.cast("int16_t*", data:getFFIPointer())
    local to = ffi.cast("int16_t*", loop:getFFIPointer())

    ffi.copy(to, from, length * channels * 2)

    for frame = 0, fade - 1 do
        local t = frame / fade
        local fade_in, fade_out = math.sin(t * math.pi / 2), math.cos(t * math.pi / 2)

        for channel = 0, channels - 1 do
            local index = frame * channels + channel
            local mixed = from[index] * fade_in + from[(length + frame) * channels + channel] * fade_out

            to[index] = math.max(-32768, math.min(32767, mixed))
        end
    end

    return loop
end

-- Makes the looping source of an atmosphere's recording, or false when there is none. A recording that can
-- not be made ready to loop plays as it is.
local function make_source(name)
    local track = TRACKS[name]
    if track == nil or not love.audio or not love.filesystem.getInfo(track.file) then return false end

    local ok, data = pcall(make_looping_data, track.file)
    local source

    if ok then
        source = love.audio.newSource(data, "static")
    else
        local plain_ok, plain = pcall(love.audio.newSource, track.file, "static")
        source = plain_ok and plain or false
    end

    if source then source:setLooping(true) end

    return source
end

-- Returns the source of an atmosphere's music (made once), or nil when it has none.
local function get_source(name)
    if made[name] == nil then made[name] = make_source(name) end

    return made[name] or nil
end

-- Makes the sources of all the recordings now, so that the first music does not stall the game while a file
-- is read and prepared.
function background.load()
    for name in pairs(TRACKS) do get_source(name) end
end

-- Per frame (dt in seconds): the music of the atmosphere the player plays in fades in (and starts) while the
-- sound mode allows it, every other fades out (and is paused at silence); the volume follows the settings.
function background.update(dt)
    if not love.audio then return end

    local wanted = atmosphere.get()
    if not sounds.is_allowed("background") then wanted = nil end

    for name, track in pairs(TRACKS) do
        local target = (name == wanted and get_source(name) ~= nil) and 1 or 0
        local step = FADE_SPEED * dt
        local level = background.levels[name]

        level = level + math.max(-step, math.min(step, target - level))
        background.levels[name] = level

        local source = get_source(name)
        if source then
            if level > 0 then
                if not source:isPlaying() then
                    source:play()
                    sounds.plays.background = sounds.plays.background + 1
                end
                source:setVolume(level * background.volume * config.sound_volume * track.gain)
            elseif source:isPlaying() then
                source:pause()
            end
        end
    end
end

return background
