-- The unsettling sounds of the horror mode (client side): the heartbeat that starts when a player hesitates,
-- a faint low hum that comes and goes, the opponent's duller heartbeat heard from one side while they
-- hesitate, a very quiet rustle of a card from the dark side now and then and a rare muffled knock. They
-- are played through client/sounds.lua (which owns the clips, the sound mode and the volume of
-- everything), only in the horror mode (client/horror/init.lua; each effect also has its own switch in
-- config.lua, and the hum only plays in the sound mode "all"). Updated every frame by client/hud.lua.

local love = require "love"
local config = require "config"
local horror_config = require "client/horror/config"
local horror = require "client/horror"
local sounds = require "client/sounds"

local ambience = {}

-- Our heartbeat: seconds between two beats when the player has just started to hesitate (stress 0) and when
-- they are at their limit (stress 1); in between the heart speeds up with the stress. It is quiet at first
-- and gets louder: this volume factor at stress 0, 1 at stress 1.
local HEARTBEAT_CALM_INTERVAL = 1.1
local HEARTBEAT_PANIC_INTERVAL = 0.55
local HEARTBEAT_MIN_VOLUME = 0.4

-- The opponent's heartbeat: the same clip as ours, but lower and duller (pitch factor), from one side.
-- Seconds between its beats when they just started to hesitate and when they are at their limit; its volume
-- factor at stress 0 (1 at stress 1).
local OPPONENT_HEARTBEAT_PITCH = 0.72
local OPPONENT_HEARTBEAT_CALM_INTERVAL = 1.3
local OPPONENT_HEARTBEAT_PANIC_INTERVAL = 0.7
local OPPONENT_HEARTBEAT_MIN_VOLUME = 0.3
-- How far to the left or right (the listener is at 0) the opponent's heartbeat and the rustles are heard.
local SIDE_DISTANCE = 0.9
-- Largest random change of the pitch of the heartbeat, up or down (0.06 = 6 %).
local PITCH_VARIATION = 0.06

-- The phantom rustle: a card sound slowed down to this pitch range; it only comes when nothing has been
-- heard for PHANTOM_QUIET_TIME seconds.
local PHANTOM_PITCH_MIN = 0.55
local PHANTOM_PITCH_MAX = 0.75
local PHANTOM_QUIET_TIME = 4

-- The knocks: recordings of a knock on wood; one of them is played from one side, muffled, with a little
-- random pitch change (volume: relative to horror_config.knock_volume; the clips peak at 0 dBFS).
local KNOCK_CLIPS = {
    {file = "assets/sounds/knock_1.wav", volume = 1.0},
    {file = "assets/sounds/knock_2.mp3", volume = 1.0},
    {file = "assets/sounds/knock_3.wav", volume = 1.0}
}
local KNOCK_PITCH_VARIATION = 0.1

-- The hum: a looping 8 second sound made in code (the sampling rate is low because it only has low tones).
local AMBIENT_RATE = 11025
local AMBIENT_SECONDS = 8
-- How fast the hum swells in and dies away when it comes and goes (per second, like AMBIENT_FOLLOW_SPEED).
local AMBIENT_GATE_SPEED = 0.4
-- How fast the hum fades with the player's stress (per second) and how long and how deep it dips when the
-- turn passes to the opponent.
local AMBIENT_FOLLOW_SPEED = 2
local AMBIENT_DUCK_TIME = 0.5
local AMBIENT_DUCK_LEVEL = 0.15

-- Seconds until our next heartbeat is due.
local heartbeat_timer = 0
-- Seconds until the opponent's next heartbeat is due, and the side it is heard from.
local opponent_heartbeat_timer = 0
local opponent_heartbeat_side
-- Seconds until the next phantom rustle may come (nil = not drawn yet).
local phantom_timer = nil
-- Seconds until the next knock may come (nil = not drawn yet) and the clip used last.
local knock_timer = nil
local last_knock_index
-- The hum comes and goes: ambient_gate_open says whether it is "on" now, ambient_gate_timer the seconds
-- until it switches (nil = not drawn yet) and ambient_gate how loud it is because of that (0..1, it swells
-- slowly).
local ambient_gate_open = false
local ambient_gate_timer
local ambient_gate = 0
-- The hum: its source, how loud it is now relative to its full volume (0..1, follows the stress), seconds
-- left of the dip, and whether it was our turn in the last frame.
local ambient_source
local ambient_level = 1
local ambient_duck = 0
local was_my_turn = false

-- The volume the hum was given last (for tests).
ambience.ambient_volume_now = 0

-- The player's own volume (0..1, a share of config.sound_volume) of the heartbeats (ours and the opponent's);
-- the settings screen changes it.
ambience.heartbeat_volume = 1

-- These sounds are counted like the others (sounds.plays).
sounds.plays.heartbeat = 0
sounds.plays.opponent_heartbeat = 0
sounds.plays.phantom = 0
sounds.plays.knock = 0

-- Loads the clips now, so that the first sound does not stall the game while a file is read.
function ambience.load()
    sounds.get_mono_template(sounds.HEARTBEAT_CLIP.file)
    sounds.get_mono_template(sounds.CARD_CLIPS[1].file)
    for _, clip in ipairs(KNOCK_CLIPS) do
        sounds.get_mono_template(clip.file)
    end
end

-- Per frame (dt in seconds) while a player is hesitating: plays a heartbeat every few seconds when
-- `is_beating` is true (the player has taken longer than the first limit and the glass has not cracked),
-- faster and louder the higher the stress (0..1) is. When it is false the timer is reset, so the next time
-- the heart starts at once. Only in the horror mode.
function ambience.update_heartbeat(dt, stress, is_beating)
    if not is_beating or stress <= 0 or config.sound_volume <= 0 or ambience.heartbeat_volume <= 0 or
       not horror.is_master_on() then
        heartbeat_timer = 0
        return
    end

    heartbeat_timer = heartbeat_timer - dt

    if heartbeat_timer <= 0 then
        local clip = sounds.HEARTBEAT_CLIP
        local volume = (HEARTBEAT_MIN_VOLUME + (1 - HEARTBEAT_MIN_VOLUME) * stress) * clip.volume *
                       config.sound_volume * ambience.heartbeat_volume
        sounds.play_clip(clip, "heartbeat", volume, 1 + (love.math.random() * 2 - 1) * PITCH_VARIATION * 0.5)

        heartbeat_timer = HEARTBEAT_CALM_INTERVAL + (HEARTBEAT_PANIC_INTERVAL - HEARTBEAT_CALM_INTERVAL) * stress
    end
end

-- Silences the heart at once (almost: it fades out quickly): the glass has cracked.
function ambience.stop_heartbeat()
    heartbeat_timer = 0
    sounds.fade_out_kind("heartbeat")
end

-- Per frame while the opponent is thinking: when they have taken longer than the first limit (stress > 0)
-- their heart beats too - duller and lower than ours, from one side, and faster and louder the longer they
-- take. Same rules as update_heartbeat, but only when `is_beating` (their turn) and the effect is on.
function ambience.update_opponent_heartbeat(dt, stress, is_beating)
    if not is_beating or stress <= 0 or config.sound_volume <= 0 or ambience.heartbeat_volume <= 0 or
       not horror.is_on("opponent_heartbeat_enabled") then
        opponent_heartbeat_timer = 0
        opponent_heartbeat_side = nil
        return
    end

    opponent_heartbeat_timer = opponent_heartbeat_timer - dt

    if opponent_heartbeat_timer <= 0 then
        -- the first beat of a thinking spell picks the side it is heard from
        if opponent_heartbeat_side == nil then
            opponent_heartbeat_side = (love.math.random() < 0.5 and -1 or 1) * SIDE_DISTANCE
        end

        local volume = (OPPONENT_HEARTBEAT_MIN_VOLUME + (1 - OPPONENT_HEARTBEAT_MIN_VOLUME) * stress) *
                       horror_config.opponent_heartbeat_volume * config.sound_volume * ambience.heartbeat_volume *
                       horror.strength()
        local pitch = OPPONENT_HEARTBEAT_PITCH * (1 + (love.math.random() * 2 - 1) * PITCH_VARIATION * 0.5)
        sounds.play_clip(sounds.HEARTBEAT_CLIP, "opponent_heartbeat", volume, pitch,
                         {muffled = true, side = opponent_heartbeat_side})

        opponent_heartbeat_timer = OPPONENT_HEARTBEAT_CALM_INTERVAL +
                                   (OPPONENT_HEARTBEAT_PANIC_INTERVAL - OPPONENT_HEARTBEAT_CALM_INTERVAL) * stress
    end
end

-- Per frame: now and then, when nothing has happened on the table for a while (`is_quiet`, and no real
-- sound for PHANTOM_QUIET_TIME seconds), a very quiet, slowed-down card rustle is heard from one side, as if
-- someone in the dark moved a card. The time between two rustles is random, between
-- horror_config.phantom_interval_min and _max; it only runs down while it is quiet.
function ambience.update_phantom(dt, is_quiet)
    if not horror.is_on("phantom_enabled") or config.sound_volume <= 0 then return end

    if phantom_timer == nil then
        phantom_timer = horror_config.phantom_interval_min +
                        love.math.random() * (horror_config.phantom_interval_max - horror_config.phantom_interval_min)
    end

    if not is_quiet then return end

    phantom_timer = phantom_timer - dt

    if phantom_timer <= 0 and love.timer.getTime() - sounds.get_last_activity_time() >= PHANTOM_QUIET_TIME then
        local clips = sounds.CARD_CLIPS
        local clip = clips[love.math.random(#clips)]
        local volume = horror_config.phantom_volume * config.sound_volume * horror.strength()
        local pitch = PHANTOM_PITCH_MIN + love.math.random() * (PHANTOM_PITCH_MAX - PHANTOM_PITCH_MIN)
        local side = (love.math.random() < 0.5 and -1 or 1) * SIDE_DISTANCE * 1.3

        sounds.play_clip(clip, "phantom", volume, pitch, {muffled = true, side = side})
        phantom_timer = nil
    end
end

-- Per frame: very rarely, at a random time (horror_config.knock_interval_min.._max seconds apart, counted
-- only while it is `is_quiet`), a muffled knock is heard from one side, as if someone knocked on the other
-- side of a wall.
function ambience.update_knock(dt, is_quiet)
    if not horror.is_on("knock_enabled") or config.sound_volume <= 0 then return end

    if knock_timer == nil then
        knock_timer = horror_config.knock_interval_min +
                      love.math.random() * (horror_config.knock_interval_max - horror_config.knock_interval_min)
    end

    if not is_quiet then return end

    knock_timer = knock_timer - dt

    if knock_timer <= 0 then
        local index = love.math.random(#KNOCK_CLIPS)
        if index == last_knock_index then index = index % #KNOCK_CLIPS + 1 end
        last_knock_index = index

        local clip = KNOCK_CLIPS[index]
        local volume = clip.volume * horror_config.knock_volume * config.sound_volume * horror.strength()
        local pitch = 1 + (love.math.random() * 2 - 1) * KNOCK_PITCH_VARIATION
        local side = (love.math.random() < 0.5 and -1 or 1) * SIDE_DISTANCE * 1.3

        sounds.play_clip(clip, "knock", volume, pitch, {muffled = true, side = side})
        knock_timer = nil
    end
end

-- Makes the looping hum (once): two low tones that beat slowly, a quiet octave and a bed of many very weak
-- tones that sounds like breathing noise. Every frequency has a whole number of periods in the 8 seconds, so
-- the loop has no seam. Returns the source, or nil without audio.
local function get_ambient_source()
    if ambient_source ~= nil then return ambient_source or nil end
    if not love.audio or not love.sound then return nil end

    local ok, source = pcall(function()
        local frames = AMBIENT_RATE * AMBIENT_SECONDS
        local data = love.sound.newSoundData(frames, AMBIENT_RATE, 16, 2)

        -- the bed: tones at multiples of 1/8 Hz between 20 and 200 Hz with random phases and amplitudes
        local rng = love.math.newRandomGenerator(5)
        local bed = {}
        for i = 1, 24 do
            bed[i] = {frequency = rng:random(160, 1600) / AMBIENT_SECONDS, phase = rng:random() * 2 * math.pi,
                      amplitude = 0.012 + rng:random() * 0.012}
        end

        local two_pi = 2 * math.pi
        for i = 0, frames - 1 do
            local t = i / AMBIENT_RATE
            local sample = 0.32 * math.sin(two_pi * 38 * t) + 0.24 * math.sin(two_pi * 38.75 * t) +
                           0.08 * math.sin(two_pi * 76.5 * t)

            for _, tone in ipairs(bed) do
                sample = sample + tone.amplitude * math.sin(two_pi * tone.frequency * t + tone.phase)
            end

            -- slow swell, two full periods in the loop
            sample = sample * (0.8 + 0.2 * math.sin(two_pi * 0.25 * t))

            data:setSample(i * 2, sample)
            data:setSample(i * 2 + 1, sample)
        end

        local new_source = love.audio.newSource(data, "static")
        new_source:setLooping(true)
        return new_source
    end)

    ambient_source = ok and source or false
    return ambient_source or nil
end

-- Per frame (dt in seconds): keeps the hum going at horror_config.ambient_volume. It is not there all the
-- time: it swells in for horror_config.ambient_on_min.._max seconds, then dies away for
-- horror_config.ambient_off_min.._max seconds, and so on. It also fades away while the player hesitates (it
-- follows 1 - stress, if horror_config.silence_on_stress) and dips for half a second when it is no longer
-- our turn. Without the effect (or outside the sound mode "all") the hum is stopped.
function ambience.update_ambient(dt, stress, is_my_turn)
    local source = nil
    if horror.is_on("ambient_enabled") and config.sound_volume > 0 and sounds.get_mode() == "all" then
        source = get_ambient_source()
    end

    if source == nil then
        if ambient_source then ambient_source:stop() end
        ambience.ambient_volume_now = 0
        return
    end

    -- the hum switches between "on" and "off" at random times
    if ambient_gate_timer == nil then
        ambient_gate_timer = horror_config.ambient_off_min +
                             love.math.random() * (horror_config.ambient_off_max - horror_config.ambient_off_min)
    end

    ambient_gate_timer = ambient_gate_timer - dt
    if ambient_gate_timer <= 0 then
        ambient_gate_open = not ambient_gate_open
        local shortest = ambient_gate_open and horror_config.ambient_on_min or horror_config.ambient_off_min
        local longest = ambient_gate_open and horror_config.ambient_on_max or horror_config.ambient_off_max
        ambient_gate_timer = shortest + love.math.random() * (longest - shortest)
    end

    local gate_target = ambient_gate_open and 1 or 0
    ambient_gate = ambient_gate + (gate_target - ambient_gate) * math.min(1, dt * AMBIENT_GATE_SPEED)

    -- the turn just passed to the opponent: a short drop of the hum
    if was_my_turn and not is_my_turn then
        ambient_duck = AMBIENT_DUCK_TIME
    end
    was_my_turn = is_my_turn
    ambient_duck = math.max(0, ambient_duck - dt)

    local target = 1
    if horror_config.silence_on_stress then target = 1 - stress end
    if ambient_duck > 0 then target = math.min(target, AMBIENT_DUCK_LEVEL) end

    local follow = math.min(1, dt * AMBIENT_FOLLOW_SPEED * (ambient_duck > 0 and 4 or 1))
    ambient_level = ambient_level + (target - ambient_level) * follow

    local volume = ambient_level * ambient_gate * horror_config.ambient_volume * config.sound_volume *
                   horror.strength()
    ambience.ambient_volume_now = volume
    source:setVolume(volume)

    -- no need to keep it running while it is inaudible
    if volume < 0.0005 then
        if source:isPlaying() then source:stop() end
    elseif not source:isPlaying() then
        source:play()
    end
end

-- Stops the hum (when the game scene is left).
function ambience.stop_ambient()
    if ambient_source then ambient_source:stop() end
    ambience.ambient_volume_now = 0
    ambient_gate, ambient_gate_open, ambient_gate_timer = 0, false, nil
end

return ambience
