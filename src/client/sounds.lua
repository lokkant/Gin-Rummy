-- Sound effects of the game scene (client): the sound of a card (handed over, taken or put on the discard
-- pile), the click of a button, the soft sounds of the cursor coming on a card and of a card being picked,
-- a soft "no" for an invalid move, the crack of the screen when a player takes
-- far too long (see client/impatience.lua), and a "wall" (low-pass filter and reverb) on the sounds of the
-- opponent's cards.
-- It also owns the sound mode, the clips and play_clip, which the sounds of the horror mode (the
-- heartbeats, the hum, ...: client/horror/ambience.lua) play through. Every sound is played with a slightly
-- different pitch each time, so repeats do not sound identical. Used by client/hud.lua,
-- client/messages.lua, client/input.lua and scenes/layoff_scene.lua. Without an audio device (or with the
-- audio module disabled) everything here does nothing.

local love = require "love"
local config = require "config"
local horror = require "client/horror"

local sounds = {}

-- The clips that suit a pane of glass cracking at once. volume: how loud the clip is played relative to
-- config.sound_volume (the loudest ones peak at 0 dBFS, so they are turned down a bit); length: seconds
-- after which the clip is faded out and stopped, for clips with a long tail (nil = play it all).
local CRACK_CLIPS = {
    {file = "assets/sounds/glass_02.wav", volume = 1.0},
    {file = "assets/sounds/glass_04.wav", volume = 0.75, length = 1.0},
    {file = "assets/sounds/glass_05.wav", volume = 0.8, length = 1.0}
}

-- The sounds of a card in play. A random one is played each time (never the same twice in a row), see
-- play_card.
local CARD_CLIPS = {
    {file = "assets/sounds/short-beep-of-cards_1.mp3", volume = 0.5},
    {file = "assets/sounds/short-beep-of-cards_2.mp3", volume = 0.5},
    {file = "assets/sounds/short-beep-of-cards_3.mp3", volume = 0.5}
}
-- client/horror/ambience.lua slows one of them down for its rustle.
sounds.CARD_CLIPS = CARD_CLIPS
-- Shortest time between two card sounds (a card is handed over about every 0.033 s when the game deals at
-- 60 frames per second, so every card gets its sound, but a very fast machine does not pile them up).
-- Largest random pitch change and largest random volume change of a card sound (0.08 = 8 %).
local MIN_CARD_INTERVAL = 0.03
local CARD_PITCH_VARIATION = 0.08
local CARD_VOLUME_VARIATION = 0.12

-- The clicks of the buttons (menus, the settings screen, the buttons of the table). A random one is played
-- each time (never the same twice in a row), see play_click; volume is relative to config.sound_volume (the
-- recordings are of different loudness) and the largest random pitch change is CLICK_PITCH_VARIATION.
local CLICK_CLIPS = {
    {file = "assets/sounds/click_2.wav", volume = 0.15},
    }
local CLICK_PITCH_VARIATION = 0.04

-- The sound of the cursor coming onto a card of the hand and the sound of a card being picked with a click
-- (put back with a lower pitch). Both are quiet and short and dull (the highs are taken out, see
-- DULL_CUTOFF); the hover is not played more often than every HOVER_MIN_INTERVAL seconds (the cursor
-- sweeping over the hand must not turn it into a rattle).
local HOVER_CLIP = {file = "assets/sounds/card_hover.wav"}
local SELECT_CLIP = {file = "assets/sounds/card_select.wav"}
-- How dull the sounds with the option `dull` are: the frequency (Hz) above which they are cut (twice a
-- one-pole low-pass filter, 12 dB per octave), and the most the dull clip may be made louder to make up for
-- what the filter took away (a share of the original loudness is kept).
local DULL_CUTOFF = 900
local DULL_MAX_GAIN = 3
local HOVER_MIN_INTERVAL = 0.05
local HOVER_PITCH_VARIATION = 0.06
local SELECT_PITCH_VARIATION = 0.04
local UNSELECT_PITCH = 0.85
local last_hover_time = -1

-- The soft sound of an invalid move. Its loudness is config.failure_volume. A new one is not started
-- within FAILURE_COOLDOWN seconds of the last (repeated clicks must not turn it into a buzz).
local FAILURE_CLIP = {file = "assets/sounds/failure.wav"}
local FAILURE_COOLDOWN = 0.3
local FAILURE_PITCH_VARIATION = 0.04

-- One double beat of the heart ("lub-dub"); client/horror/ambience.lua plays it for both hearts.
local HEARTBEAT_CLIP = {file = "assets/sounds/heartbeat.wav", volume = 1.0}
sounds.HEARTBEAT_CLIP = HEARTBEAT_CLIP
-- Seconds in which sounds that are stopped (see fade_out_kind) fade out.
local STOP_FADE_TIME = 0.08

-- The sound modes of the settings screen, in the order they are cycled through: everything, only the
-- sounds that belong to the game itself (ESSENTIAL_KINDS), nothing.
local MODES = {"all", "essential", "off"}
-- The kinds of sound (see sounds.plays) that stay in the "essential" mode: the glass, the cards, the sound of
-- an invalid move and our heartbeat (client/horror/ambience.lua) or the hum of the lamp that takes its place
-- in the standard mode (client/standard/hum.lua) or the neigh of the unicorn one (client/unicorn/neigh.lua).
-- The rest (the other unsettling sounds of that file) is
-- there to distract.
local ESSENTIAL_KINDS = {crack = true, card = true, click = true, card_select = true, failure = true,
                         heartbeat = true, lamp_hum = true, neigh = true}
local mode_index = 1

-- Seconds of the fade-out at the end of a shortened clip.
local FADE_TIME = 0.25
-- Largest random change of the pitch of crack and heartbeat sounds, up or down (0.06 = 6 %).
local PITCH_VARIATION = 0.06

-- template sources by file name (false when a file could not be loaded) and the clones now playing.
local templates = {}
local playing = {}

-- The player's own volume (0..1, a share of config.sound_volume) of the breaking glass; the settings screen
-- changes it.
sounds.crack_volume = 1

-- The player's own volume (0..1) of every sound of the cards: dealing, drawing and discarding, the cursor
-- coming onto a card and a card being picked (a share of config.sound_volume, on top of the opponent's cards
-- volume for their cards); the settings screen changes it.
sounds.card_volume = 1

-- The loudness of the sound of the cursor coming onto a card and of the sound of a card being picked at
-- sounds.card_volume 1 (shares of config.sound_volume; these recordings are loud, so the values are small).
local HOVER_LOUDNESS = 0.15
local SELECT_LOUDNESS = 0.1

-- How many sounds of each kind were started since the program began: {crack, card, click, card_hover,
-- card_select, failure}.
-- Lets tests check that a sound was triggered without listening to it.
-- client/horror/ambience.lua adds its own kinds.
sounds.plays = {crack = 0, card = 0, click = 0, card_hover = 0, card_select = 0, failure = 0}
-- The file, volume, pitch, wall (muffled), dullness and side of the sound started last; also only for tests.
sounds.last_play = nil

-- Time (love.timer.getTime) of the last real sound on the table; the phantom waits until it is long ago.
local last_activity_time = -100
-- Whether the "room" effect (reverb) is available: nil = not tried yet.
local room_effect_ready
-- When the last card sound started and which card clip it used.
local last_card_time = -1
local last_card_clip_index
local last_click_clip_index
local last_failure_time = -1

-- True when the current sound mode lets this kind of sound play.
local function is_kind_allowed(kind)
    local mode = MODES[mode_index]
    return mode == "all" or (mode == "essential" and ESSENTIAL_KINDS[kind] == true)
end

-- True when the current sound mode lets this kind of sound play (public for client/standard/hum.lua, which
-- has a source of its own).
function sounds.is_allowed(kind)
    return is_kind_allowed(kind)
end

-- Returns the loaded source of a clip, or nil if audio is unavailable or the file is missing.
local function get_template(file)
    if not love.audio then return nil end

    if templates[file] == nil then
        local ok, source = pcall(love.audio.newSource, file, "static")
        templates[file] = ok and source or false
    end

    return templates[file] or nil
end

-- Loads a clip file now (public), so that the first sound of it does not stall the game while it is read.
function sounds.preload(file)
    get_template(file)
end

-- Returns a mono version of a clip (needed to place a sound to the left or right), or nil. Stereo files are
-- mixed down once.
local function get_mono_template(file)
    if not love.audio or not love.sound then return nil end

    local key = file .. "#mono"
    if templates[key] == nil then
        local ok, source = pcall(function()
            local data = love.sound.newSoundData(file)
            if data:getChannelCount() == 1 then
                return love.audio.newSource(data, "static")
            end

            local mono = love.sound.newSoundData(data:getSampleCount(), data:getSampleRate(), data:getBitDepth(), 1)
            for i = 0, data:getSampleCount() - 1 do
                mono:setSample(i, (data:getSample(i * 2) + data:getSample(i * 2 + 1)) / 2)
            end
            return love.audio.newSource(mono, "static")
        end)
        templates[key] = ok and source or false
    end

    return templates[key] or nil
end

-- Returns a dull copy of `data` (a SoundData): the highs above DULL_CUTOFF are filtered out, then the clip is
-- made louder again, up to DULL_MAX_GAIN times and never past the full scale, so that it is about as loud as
-- the original. Public, so that tests can look at the result.
function sounds.make_dull(data)
    local channels, count = data:getChannelCount(), data:getSampleCount()
    local dull = love.sound.newSoundData(count, data:getSampleRate(), data:getBitDepth(), channels)
    local coefficient = 1 - math.exp(-2 * math.pi * DULL_CUTOFF / data:getSampleRate())
    local energy_before, energy_after = 0, 0

    for channel = 0, channels - 1 do
        local first, second = 0, 0

        for i = 0, count - 1 do
            local x = data:getSample(i * channels + channel)

            first = first + coefficient * (x - first)
            second = second + coefficient * (first - second)
            dull:setSample(i * channels + channel, second)
            energy_before = energy_before + x * x
            energy_after = energy_after + second * second
        end
    end

    local gain = 1
    if energy_after > 0 then gain = math.min(DULL_MAX_GAIN, math.sqrt(energy_before / energy_after)) end

    for i = 0, count * channels - 1 do
        dull:setSample(i, math.max(-1, math.min(1, dull:getSample(i) * gain)))
    end

    return dull
end

-- Returns a dull version of a clip (see sounds.make_dull), made once, or nil when it cannot be made.
local function get_dull_template(file)
    if not love.audio or not love.sound then return nil end

    local key = file .. "#dull"
    if templates[key] == nil then
        local ok, source = pcall(function()
            return love.audio.newSource(sounds.make_dull(love.sound.newSoundData(file)), "static")
        end)
        templates[key] = ok and source or false
    end

    return templates[key] or nil
end

-- Makes the "room" reverb once, if the audio system supports effects. Returns true when it can be used.
local function is_room_effect_ready()
    if room_effect_ready == nil then
        room_effect_ready = false

        if love.audio and love.audio.isEffectsSupported and love.audio.isEffectsSupported() then
            room_effect_ready = pcall(love.audio.setEffect, "room",
                                      {type = "reverb", decaytime = 2.8, density = 0.85, gain = 0.32})
        end
    end

    return room_effect_ready
end

-- Makes a source sound as if it came from behind a wall: a low-pass filter takes the highs away and the
-- room reverb is added. Does nothing without effect support or when config.room_reverb is off.
local function muffle(source)
    if not horror.is_on("room_reverb") or not is_room_effect_ready() then return end

    pcall(source.setFilter, source, {type = "lowpass", volume = 1, highgain = 0.25})
    pcall(source.setEffect, source, "room")
end

-- Starts a clone of `clip` at `volume` and `pitch` (the clone lets sounds of one clip overlap) and
-- remembers it as `kind` so that update() can fade it out. options (all optional): muffled = true plays it
-- "through a wall", dull = true plays a copy with the highs taken out (sounds.make_dull), side = a number
-- (negative = left, positive = right) places it to one side and makes the clip mono. Returns false when the
-- clip is not available.
local function play_clip(clip, kind, volume, pitch, options)
    options = options or {}

    if not is_kind_allowed(kind) then return false end

    local template
    if options.side then
        template = get_mono_template(clip.file)
    elseif options.dull then
        template = get_dull_template(clip.file)
    else
        template = get_template(clip.file)
    end
    if template == nil then return false end

    local source = template:clone()
    source:setPitch(pitch)
    source:setVolume(volume)

    if options.muffled then muffle(source) end
    if options.side then
        source:setRelative(true)
        source:setPosition(options.side, 0, 0)
    end

    source:play()

    table.insert(playing, {source = source, kind = kind, age = 0, length = clip.length, volume = volume})
    sounds.plays[kind] = sounds.plays[kind] + 1
    sounds.last_play = {file = clip.file, volume = volume, pitch = pitch, muffled = options.muffled,
                        side = options.side, dull = options.dull}

    -- phantom rustles and the heart are not "something happening" on the table
    if kind == "card" or kind == "failure" or kind == "crack" then
        last_activity_time = love.timer.getTime()
    end
    return true
end

-- Starts a clone of `clip` like the local play_clip (see there); public for the unsettling sounds of
-- client/horror/ambience.lua. Returns false when the sound mode or the clip does not allow it.
function sounds.play_clip(clip, kind, volume, pitch, options)
    return play_clip(clip, kind, volume, pitch, options)
end

-- Returns the mono version of a clip file (see get_mono_template), or nil.
function sounds.get_mono_template(file)
    return get_mono_template(file)
end

-- Returns the time (love.timer.getTime) of the last card, failure or crack sound.
function sounds.get_last_activity_time()
    return last_activity_time
end

-- Returns the current sound mode: "all", "essential" or "off".
function sounds.get_mode()
    return MODES[mode_index]
end

-- Switches to the given sound mode ("all", "essential" or "off"; anything else changes nothing).
function sounds.set_mode(mode)
    local steps = 0
    while MODES[mode_index] ~= mode and steps < #MODES do
        sounds.cycle_mode()
        steps = steps + 1
    end
end

-- Switches to the next sound mode (all -> essential -> off -> all). Sounds that the new mode does not allow
-- are cut off at once.
function sounds.cycle_mode()
    mode_index = mode_index % #MODES + 1

    for i = #playing, 1, -1 do
        if not is_kind_allowed(playing[i].kind) then
            playing[i].source:stop()
            table.remove(playing, i)
        end
    end
end

-- Loads all clips now, so that the first sound does not stall the game while a file is read.
function sounds.load()
    for _, clip in ipairs(CRACK_CLIPS) do
        get_template(clip.file)
    end
    for _, clip in ipairs(CARD_CLIPS) do
        get_template(clip.file)
    end
    for _, clip in ipairs(CLICK_CLIPS) do
        get_template(clip.file)
    end
    get_dull_template(HOVER_CLIP.file)
    get_dull_template(SELECT_CLIP.file)
    get_template(FAILURE_CLIP.file)
    get_template(HEARTBEAT_CLIP.file)
    is_room_effect_ready()
end

-- Plays a random crack clip (at config.sound_volume and sounds.crack_volume, with a small random pitch
-- change).
function sounds.play_crack()
    if config.sound_volume <= 0 or sounds.crack_volume <= 0 then return end

    local clip = CRACK_CLIPS[love.math.random(#CRACK_CLIPS)]
    local volume = clip.volume * config.sound_volume * sounds.crack_volume
    play_clip(clip, "crack", volume, 1 + (love.math.random() * 2 - 1) * PITCH_VARIATION)
end

-- Returns a random index from 1 to `count` that differs from `last_index` (when there is a choice).
local function pick_other_index(count, last_index)
    if count == 1 then return 1 end

    local index = love.math.random(count - 1)
    if last_index ~= nil and index >= last_index then
        index = index + 1
    end
    return index
end

-- Returns a random index into CARD_CLIPS that differs from the last one used (when there is a choice).
local function pick_card_clip_index()
    return pick_other_index(#CARD_CLIPS, last_card_clip_index)
end

-- Plays the sound of a card: dealt or drawn into a hand, or put on the discard pile. A random clip is used
-- and every play differs a little from the others in pitch and volume. loudness (0..1) scales it, e.g.
-- quieter for the opponent's cards; behind_wall = true muffles it (the opponent's cards). Sounds that would
-- follow the previous one by less than MIN_CARD_INTERVAL are skipped. sounds.card_volume scales it too.
function sounds.play_card(loudness, behind_wall)
    loudness = loudness * sounds.card_volume
    if config.sound_volume <= 0 or loudness <= 0 then return end

    local now = love.timer.getTime()
    if now - last_card_time < MIN_CARD_INTERVAL then return end

    local index = pick_card_clip_index()
    local clip = CARD_CLIPS[index]
    local volume = clip.volume * loudness * config.sound_volume *
                   (1 + (love.math.random() * 2 - 1) * CARD_VOLUME_VARIATION)
    local pitch = 1 + (love.math.random() * 2 - 1) * CARD_PITCH_VARIATION

    if play_clip(clip, "card", volume, pitch, {muffled = behind_wall}) then
        last_card_time = now
        last_card_clip_index = index
    end
end

-- Returns the index of a random click recording that can be played and is not the one used last (when there
-- is a choice), or nil when none can be played (the files are missing).
local function pick_click_clip_index()
    local available = {}

    for index, clip in ipairs(CLICK_CLIPS) do
        if index ~= last_click_clip_index and get_template(clip.file) ~= nil then
            table.insert(available, index)
        end
    end

    if #available > 0 then return available[love.math.random(#available)] end

    local last = CLICK_CLIPS[last_click_clip_index or 0]
    if last ~= nil and get_template(last.file) ~= nil then return last_click_clip_index end

    return nil
end

-- Plays the click of a button: a random one of CLICK_CLIPS (not the same twice in a row) at
-- config.sound_volume with a small random pitch change.
function sounds.play_click()
    if config.sound_volume <= 0 then return end

    local index = pick_click_clip_index()
    if index == nil then return end

    local clip = CLICK_CLIPS[index]
    local pitch = 1 + (love.math.random() * 2 - 1) * CLICK_PITCH_VARIATION

    if play_clip(clip, "click", clip.volume * config.sound_volume, pitch) then
        last_click_clip_index = index
    end
end

-- Plays the soft sound of the cursor coming onto a card of the hand, at most once per HOVER_MIN_INTERVAL
-- seconds, at HOVER_LOUDNESS * sounds.card_volume of config.sound_volume with a small random pitch change.
function sounds.play_card_hover()
    if config.sound_volume <= 0 or sounds.card_volume <= 0 then return end

    local now = love.timer.getTime()
    if now - last_hover_time < HOVER_MIN_INTERVAL then return end

    local pitch = 1 + (love.math.random() * 2 - 1) * HOVER_PITCH_VARIATION

    local volume = HOVER_LOUDNESS * sounds.card_volume * config.sound_volume

    if play_clip(HOVER_CLIP, "card_hover", volume, pitch, {dull = true}) then
        last_hover_time = now
    end
end

-- Plays the sound of a card being picked with a click (`is_picked` true) or put back (a lower pitch), at
-- SELECT_LOUDNESS * sounds.card_volume of config.sound_volume with a small random pitch change.
function sounds.play_card_select(is_picked)
    if config.sound_volume <= 0 or sounds.card_volume <= 0 then return end

    local variation = 1 + (love.math.random() * 2 - 1) * SELECT_PITCH_VARIATION
    local pitch = (is_picked and 1 or UNSELECT_PITCH) * variation

    play_clip(SELECT_CLIP, "card_select", SELECT_LOUDNESS * sounds.card_volume * config.sound_volume, pitch,
              {dull = true})
end

-- Plays the soft sound of an invalid move (a move out of turn, a card that may not be played, ...). Quiet
-- on purpose (config.failure_volume), at most once per FAILURE_COOLDOWN seconds.
function sounds.play_failure()
    if config.sound_volume <= 0 or config.failure_volume <= 0 then return end

    local now = love.timer.getTime()
    if now - last_failure_time < FAILURE_COOLDOWN then return end

    local volume = config.failure_volume * config.sound_volume
    local pitch = 1 + (love.math.random() * 2 - 1) * FAILURE_PITCH_VARIATION

    if play_clip(FAILURE_CLIP, "failure", volume, pitch) then
        last_failure_time = now
    end
end

-- Silences the sounds of this kind at once (almost: they fade out within STOP_FADE_TIME).
function sounds.fade_out_kind(kind)
    for _, entry in ipairs(playing) do
        if entry.kind == kind then
            entry.stopping = STOP_FADE_TIME
        end
    end
end

-- Per frame (dt in seconds): fades out and stops the clips that are cut short or being stopped, and
-- forgets finished ones.
function sounds.update(dt)
    for i = #playing, 1, -1 do
        local entry = playing[i]
        entry.age = entry.age + dt

        if entry.stopping then
            entry.stopping = entry.stopping - dt
            if entry.stopping <= 0 then
                entry.source:stop()
                table.remove(playing, i)
            else
                entry.source:setVolume(entry.volume * entry.stopping / STOP_FADE_TIME)
            end
        elseif not entry.source:isPlaying() then
            table.remove(playing, i)
        elseif entry.length and entry.age >= entry.length then
            entry.source:stop()
            table.remove(playing, i)
        elseif entry.length and entry.age > entry.length - FADE_TIME then
            entry.source:setVolume(entry.volume * (entry.length - entry.age) / FADE_TIME)
        end
    end
end

return sounds
