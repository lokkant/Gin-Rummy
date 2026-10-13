-- The hum of the lamp (client side), the standard mode's counterpart of the heartbeat of the horror mode:
-- while the player takes too long, a looping electric buzz is heard and gets louder as their stress grows
-- (the eye of the horror mode would redden and the heart would beat faster). It plays from the moment the
-- stress starts to grow until the glass cracks or the player moves, and fades away after that. It is made of
-- two recordings that play together (the buzz and, under it, the quieter crackle of the lamp). Each is
-- played through its own looping source so that the volume can follow the stress every frame; the sound
-- mode of client/sounds.lua still applies (the kind "lamp_hum" is one of the essential sounds). Updated
-- every frame by client/hud.lua; only in the standard mode (not the horror mode).

local love = require "love"
local config = require "config"
local horror = require "client/horror"
local sounds = require "client/sounds"

local hum = {}

-- The level (the root mean square of the samples) the main recording is made to, and the highest a sample
-- may get. The recordings are made ready when they are first needed (see make_looping_data): the first
-- skip_start seconds and the last skip_end seconds are cut off, the end is faded into the beginning over
-- `fade` seconds so that the loop has no seam, and the whole is set to the level of the layer.
local TARGET_RMS = 0.01
local MAX_PEAK = 0.9

-- How loud the second recording is compared with the main one (its level is that share of TARGET_RMS).
local SECOND_LAYER_SHARE = 0.5

-- The layers that play together. file; skip_start, skip_end and fade (seconds) for the loop; rms: the level
-- it is made to; is_random_start: it starts at a random place of its recording every time (an irregular
-- crackle should not begin the same way each time); counter: the kind of sounds.plays it is counted as.
-- The main one has a click in its first second, which skip_start cuts off.
local LAYERS = {
    {file = "assets/sounds/neon-buzzing.mp3", skip_start = 1.5, skip_end = 0.1, fade = 0.6,
     rms = TARGET_RMS, counter = "lamp_hum"},
    {file = "assets/sounds/lamp.mp3", skip_start = 0, skip_end = 0, fade = 0.5,
     rms = TARGET_RMS * SECOND_LAYER_SHARE, is_random_start = true, counter = "lamp_crackle"}
}

-- The loudness (a share of the full volume) follows the stress along a curve: STRESS_POWER below 1 makes it
-- grow steeply at first and less and less the longer the stress lasts, so the end is not a roar. MIN_LEVEL
-- is what it never goes under while it plays. The pitch of the main layer rises only a little with the
-- stress (PITCH_RISE: 0.08 = 8 % at most, along the same curve); more would sound like a motor revving up.
local MIN_LEVEL = 0.02
local STRESS_POWER = 0.5
local PITCH_RISE = 0.08

-- How fast the volume follows the stress (per second: a slow rise keeps the start from being abrupt even
-- though the curve is steep there) and how fast it fades when the hum is no longer wanted.
local FOLLOW_SPEED = 1.2
local FADE_SPEED = 8

-- The player's own volume of the hum (0..1, a share of config.sound_volume); the settings screen changes it.
hum.volume = 1

-- The volume (of the main layer) and the pitch the sources were given last, for tests.
hum.volume_now = 0
hum.pitch_now = 1

-- The made layers (nil before the first try): {source, data, gain} for each of LAYERS that could be made
-- (source is false for one that could not), and how loud the hum is now relative to its full volume (0..1).
local made_layers
local level = 0

-- The layers are counted like the other sounds (sounds.plays), once for every time the hum starts.
for _, layer in ipairs(LAYERS) do
    sounds.plays[layer.counter] = 0
end

-- Reads the recording of `layer` and makes the data of the loop out of it, as described at TARGET_RMS.
-- Returns the SoundData and the gain applied. Takes a fraction of a second, so hum.load does it at the start.
local function make_looping_data(layer)
    local data = love.sound.newSoundData(layer.file)
    local rate, channels = data:getSampleRate(), data:getChannelCount()
    local first = math.floor(layer.skip_start * rate)
    local last = data:getSampleCount() - math.floor(layer.skip_end * rate)
    local fade = math.floor(layer.fade * rate)
    local length = last - first - fade

    -- the level of what is kept (every fourth frame is enough to know it)
    local sum, peak, count = 0, 0, 0
    for frame = first, last - 1, 4 do
        for channel = 0, channels - 1 do
            local value = data:getSample(frame * channels + channel)
            sum = sum + value * value
            peak = math.max(peak, math.abs(value))
            count = count + 1
        end
    end

    local rms = math.sqrt(sum / count)
    local gain = math.min(layer.rms / math.max(rms, 1e-6), MAX_PEAK / math.max(peak, 1e-6))

    -- the start of the loop is the faded-in tail of the clip, so that the end of the loop (which is the
    -- sample just before that tail) runs on into it without a jump
    local loop = love.sound.newSoundData(length, rate, 16, channels)
    for frame = 0, length - 1 do
        local t = frame / fade

        for channel = 0, channels - 1 do
            local value = data:getSample((first + frame) * channels + channel)

            if frame < fade then
                local tail = data:getSample((last - fade + frame) * channels + channel)
                value = value * math.sin(t * math.pi / 2) + tail * math.cos(t * math.pi / 2)
            end

            loop:setSample(frame * channels + channel, math.max(-1, math.min(1, value * gain)))
        end
    end

    return loop, gain
end

-- Makes one layer: its looping data and a looping source. A layer that can not be made ready plays its plain
-- file; one that has no file gives {source = false}.
local function make_layer(layer)
    local ok, data, gain = pcall(make_looping_data, layer)
    local source

    if ok then
        source = love.audio.newSource(data, "static")
    else
        print("The hum of the lamp could not be made ready:", layer.file, data)
        data, gain = nil, 1

        local plain_ok, plain = pcall(love.audio.newSource, layer.file, "static")
        source = plain_ok and plain or false
    end

    if source then source:setLooping(true) end

    return {source = source, data = data, gain = gain}
end

-- Returns the made layers (made once), an empty list without audio.
local function get_layers()
    if made_layers == nil then
        made_layers = {}

        if love.audio then
            for index, layer in ipairs(LAYERS) do
                made_layers[index] = make_layer(layer)
            end
        end
    end

    return made_layers
end

-- Makes the recordings ready now, so that the hum does not stall the game when it first starts.
function hum.load()
    get_layers()
end

-- Returns the sound data of the loop of the layer number `index` (1 = the main one) and the gain applied to
-- its recording (nil and 1 before it is made); for tests.
function hum.get_loop(index)
    local layer = made_layers and made_layers[index or 1]

    if layer == nil then return nil, 1 end
    return layer.data, layer.gain
end

-- Stops the sources of all layers.
local function stop_sources()
    for _, layer in ipairs(made_layers or {}) do
        if layer.source then layer.source:stop() end
    end
end

-- Per frame (dt in seconds): the hum is wanted while `is_active` (the player is hesitating and the glass has
-- not cracked), the standard mode is on, and the sound mode and the volumes allow it; its loudness and
-- pitch follow the stress (`stress`, 0..1) along the curve described above: quiet and low at first, loud
-- and high at the end. It follows that smoothly and fades away when it is not wanted. Both layers get the
-- same volume (the second is quieter because it was made to a lower level).
function hum.update(dt, stress, is_active)
    local is_wanted = is_active and stress > 0 and not horror.is_master_on() and config.sound_volume > 0 and
                      hum.volume > 0 and sounds.is_allowed("lamp_hum")

    local curve = math.min(1, math.max(0, stress)) ^ STRESS_POWER
    local target = is_wanted and (MIN_LEVEL + (1 - MIN_LEVEL) * curve) or 0
    local speed = is_wanted and FOLLOW_SPEED or FADE_SPEED

    if target > level then
        level = math.min(target, level + speed * dt)
    else
        level = math.max(target, level - speed * dt)
    end

    hum.volume_now = level * config.sound_volume * hum.volume

    if level <= 0 and not is_wanted then
        stop_sources()
        return
    end

    hum.pitch_now = 1 + PITCH_RISE * curve

    for index, layer in ipairs(get_layers()) do
        local source = layer.source

        if source then
            source:setVolume(hum.volume_now)
            if index == 1 then source:setPitch(hum.pitch_now) end

            if not source:isPlaying() then
                if LAYERS[index].is_random_start then
                    source:seek(love.math.random() * source:getDuration())
                end

                source:play()
                sounds.plays[LAYERS[index].counter] = sounds.plays[LAYERS[index].counter] + 1
            end
        end
    end
end

-- Silences the hum at once (the glass cracked, or the game scene is left).
function hum.stop()
    level = 0
    hum.volume_now = 0
    hum.pitch_now = 1
    stop_sources()
end

return hum
