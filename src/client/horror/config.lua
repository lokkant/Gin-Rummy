-- The numbers of the horror atmosphere (client side): the unsettling effects, each with its own switch
-- ("..._enabled") or its own size. client/horror/init.lua asks them (is_on, amount, multiplier) and the files
-- of the effects read the rest from here. The effects only work in the horror atmosphere (the player's own
-- choice, client/atmosphere.lua); a user_config.lua in the save directory may replace any of these keys
-- (see overrides.lua). All times are in seconds.

local overrides = require "overrides"

local horror_config = {
    -- How visible the red vessels in the eye are when the player is calm (0 = none, 1 = all of them).
    capillaries_base = 0.2,

    -- Every effect works in every stage of the game (for debugging). Each one has its own switch; the whole
    -- set is on in the horror atmosphere only (client/atmosphere.lua), and horror_intensity (0..1) scales
    -- how strong the effects are.
    horror_intensity = 1.0,

    -- How bright the unlit half of the table is (1 = as bright as the lit one, 0 = black). Lower = darker.
    darkness_unlit = 0.28,

    -- Pairs of pale eyes that show in the dark half of the table when nothing is near them and vanish when
    -- the cursor comes close: how many pairs, how visible they get (0..1, low = barely there), seconds the
    -- cursor must have stayed away before they appear, seconds they need to vanish, and the distance
    -- (pixels at 1080p) at which the cursor makes them vanish.
    watchers_enabled = true,
    watchers_alpha = 0.05,
    watchers_count = 4,
    watchers_idle_time = 3,
    watchers_fade_time = 0.4,
    watchers_distance = 230,

    -- A faint low hum that comes and goes (it is "on" for ambient_on_min.._max seconds, then gone for
    -- ambient_off_min.._max seconds), reverb on the opponent's card sounds (as if heard through a wall) and
    -- silence (the hum fades away) while the player hesitates. ambient_volume is relative to sound_volume.
    ambient_enabled = true,
    ambient_volume = 0.06,
    ambient_on_min = 8,
    ambient_on_max = 20,
    ambient_off_min = 40,
    ambient_off_max = 100,
    room_reverb = true,
    silence_on_stress = true,

    -- A very quiet rustle of a card from the dark side, now and then when nothing is happening: seconds
    -- between two rustles (shortest and longest) and its loudness relative to sound_volume.
    phantom_enabled = true,
    phantom_interval_min = 20,
    phantom_interval_max = 45,
    phantom_volume = 0.1,

    -- A muffled knock from one side, very rarely, at a random time when nothing is happening: seconds
    -- between two knocks (shortest and longest) and its loudness relative to sound_volume.
    knock_enabled = true,
    knock_interval_min = 90,
    knock_interval_max = 240,
    knock_volume = 0.3,

    -- The kings, queens and jacks look at the cursor (their eyes move to the side of the card where the
    -- cursor is, after a delay in seconds).
    face_gaze_enabled = true,
    face_gaze_delay = 0.35,

    -- Cards tremble more: card_nervousness multiplies the sway of the cards (1 = the original calm sway);
    -- while the opponent hesitates their cards twitch more and spread out (opponent_restlessness); the stock
    -- breathes (deck_breathing is the size change, 0 = none).
    card_nervousness = 1.8,
    opponent_restlessness = true,
    deck_breathing = 0.012,

    -- In the opponent's turn the eye now and then opens a slit and looks towards their cards, and closes
    -- again after eye_peek_duration seconds. The wait between two peeks is random, between
    -- eye_peek_interval_min and _max seconds (counted in the opponent's turns only); eye_peek_openness (0..1)
    -- is how wide it opens.
    eye_peek_enabled = true,
    eye_peek_interval_min = 20,
    eye_peek_interval_max = 45,
    eye_peek_duration = 2,
    eye_peek_openness = 0.4,

    -- The opponent's heart: in their turn, after they hesitated for the same time as ours would, a duller
    -- heartbeat is heard from one side, faster the longer they take. opponent_heartbeat_volume is relative
    -- to sound_volume.
    opponent_heartbeat_enabled = true,
    opponent_heartbeat_volume = 0.5
}

overrides.apply(horror_config)

return horror_config
