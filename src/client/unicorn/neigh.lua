-- The neigh of the unicorn atmosphere (client side), the counterpart of the heartbeat of the horror one and
-- of the hum of the standard one: when the first stretch of the player's time has passed and they have
-- started to hesitate (their stress, 0..1, has become more than zero) a horse neighs, once. It does not
-- neigh again until the next turn (the stress has fallen back to zero). It is played through
-- client/sounds.lua (the kind "neigh" is one of the essential sounds). Updated every frame by
-- client/hud.lua; only in the unicorn atmosphere.

local love = require "love"
local config = require "config"
local sounds = require "client/sounds"
local atmosphere = require "client/atmosphere"

local neigh = {}

-- The recording and how loud it is played (a share of config.sound_volume; the recording is very loud).
local CLIP = {file = "assets/sounds/horse.wav", volume = 0.35}

-- The player's own volume of the neigh (0..1, a share of config.sound_volume); the settings screen
-- changes it.
neigh.volume = 1

-- True once the neigh of this turn has sounded.
local has_neighed = false

-- The neighs are counted like the other sounds (sounds.plays).
sounds.plays.neigh = 0

-- Loads the recording now, so that the first neigh does not stall the game while a file is read.
function neigh.load()
    sounds.preload(CLIP.file)
end

-- Per frame: neighs once when `stress` has become more than zero (the first stretch of the turn is over)
-- while the player is still hesitating (`is_active`: the glass has not cracked), in the unicorn atmosphere.
-- When the stress is back at zero (the turn is over) the next turn may have its own neigh.
function neigh.update(stress, is_active)
    if stress <= 0 then
        has_neighed = false
        return
    end

    if has_neighed or not is_active or atmosphere.get() ~= "unicorn" then return end
    if config.sound_volume <= 0 or neigh.volume <= 0 then return end

    local pitch = 1 + (love.math.random() * 2 - 1) * 0.03

    if sounds.play_clip(CLIP, "neigh", CLIP.volume * config.sound_volume * neigh.volume, pitch) then
        has_neighed = true
    end
end

-- Forgets that this turn has neighed (a new game or round starts).
function neigh.reset()
    has_neighed = false
end

return neigh
