-- Tunable parameters of the game (read by the server and by the client). All times are in seconds.
-- The values below are small on purpose, for debugging; raise them for real games. A file named
-- user_config.lua in the game's save directory (love.filesystem.getSaveDirectory()) may return a table
-- with any of these keys; its values replace the ones here, so the numbers can be changed without
-- rebuilding the game.
--
-- The turn timer works like this, counted from the player's last game step (the start of their turn,
-- taking a card): after idle_warning_start the stress of the player starts to grow (the eye turns red, the
-- lamp hums louder, the unicorn watches the sand run), idle_warning_full_delay later it is at its highest
-- and at that very moment the screen cracks, and idle_loss_delay after the crack the round ends and the
-- opponent gets timeout_penalty points. Every moment is counted from the previous one, so changing one
-- number moves all the later moments with it.
-- The server decides about the timeout and sends the numbers to the clients with every "is_my_turn", so
-- both sides always agree. The clock only starts when the player's client confirms that it has shown
-- the turn ("turn_started"): a client shows a turn late, after the result banner, the deal and the
-- opponent's animations, and that time is not the player's fault.

local overrides = require "overrides"

local config = {
    -- Seconds without a game step until the stress starts to grow (the eye starts to turn red).
    idle_warning_start = 8,
    -- Seconds after the stress started to grow until it is at its highest (the iris is fiery red, the
    -- vessels are at their maximum) and the glass cracks on the screen.
    idle_warning_full_delay = 9,
    -- Seconds after the glass cracks until the round is lost by waiting (0 = at the very moment it cracks).
    idle_loss_delay = 1,
    -- Points the opponent gets when the round is lost by waiting.
    timeout_penalty = 10,
    -- Whether more people than the two players may join the game as spectators (they watch, they can not
    -- move) and what they see: all the cards of both players (spectators_see_all = true; a spectator could
    -- tell a player the cards of the opponent, which is cheating) or only what lies on the table (the
    -- hands are face down). The host chooses on the host screen; the server reads them when somebody joins.
    allow_spectators = false,
    spectators_see_all = false,
    -- The most spectators one server takes.
    max_spectators = 8,
    -- Longest wait, in seconds, for the client's "turn_started" before the clock starts anyway (so that a
    -- client that never answers can't stop the game).
    turn_ack_wait = 20,

    -- How fast the stress fades after the player moved, in "full redness" units per second.
    stress_recovery_speed = 1.0,
    -- Seconds the cracks need to heal after the player moved.
    crack_restore_time = 2.0,
    -- Opacity of the cracks (0..1); they stay faint so that everything can still be seen.
    crack_alpha = 0.45,
    -- Volume of the sound effects (0 = silent, 1 = as recorded).
    sound_volume = 0.8,
    -- Loudness of the sound of an invalid move (0 = none, 1 = as recorded), relative to sound_volume; it is
    -- kept low so that it does not get annoying.
    failure_volume = 0.4,
    -- Loudness of the card sounds that belong to the opponent (their cards being dealt, drawn, discarded),
    -- relative to our own: 0 = none, 1 = as loud as ours.
    opponent_card_volume = 0.5,

    -- The atmosphere the player plays in: "horror", "standard" or "unicorn" (client/atmosphere.lua; the
    -- settings screen changes it). The numbers of each atmosphere are in the files of its folder
    -- (client/horror/config.lua, ...).
    atmosphere = "standard",

    -- The turn timers get shorter as the match goes on: every timer_shrink_every rounds all the limits
    -- (the eye turning red, the crack, the loss by waiting) are multiplied by timer_shrink_factor once more,
    -- for both players, but never below timer_shrink_min_factor of the original. The server decides.
    timer_shrink_enabled = true,
    timer_shrink_every = 3,
    timer_shrink_factor = 0.8,
    timer_shrink_min_factor = 0.4,

    -- The computer player: its strength (1 = simple, 2 = medium, 3 = strong; chosen on the start menu) and
    -- how long it "thinks" before a move, a random time between ai_think_min and
    -- ai_think_max seconds (cut short so that it never gets near the turn timer's limits).
    ai_level = 2,
    ai_think_min = 1.0,
    ai_think_max = 3.5
}

overrides.apply(config)

return config
