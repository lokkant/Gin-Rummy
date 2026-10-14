-- The pose of the unicorn (client side): a table of numbers that say how far the unicorn is from standing
-- still (a head that is lowered or turned, a laid back ear, an open mouth). The episodes
-- (client/unicorn/episodes.lua) fill it, client/unicorn/unicorn.lua draws it. All distances are in pixels of
-- the unicorn picture; every number is 0 when the unicorn just stands.

local pose = {}

-- The point the head turns about (the root of the neck), in the coordinates of the picture.
pose.HEAD_PIVOT_X = 16
pose.HEAD_PIVOT_Y = 18

-- Creates a pose in which the unicorn stands still with its eye open. Fields:
--   head_x, head_y (the head moved right / down), head_turn (radians; positive lifts the muzzle),
--   ear (0..1, the ear laid back), tail_wave (extra waving of the tail, a share of the usual), mouth (0..1
--   open), grass (0..1 a blade of grass in the mouth), horn_glow (0..1) and eye ("open", "shut", "happy" or
--   "wide").
function pose.new()
    return {
        head_x = 0, head_y = 0, head_turn = 0, ear = 0, tail_wave = 0, mouth = 0, grass = 0, horn_glow = 0,
        eye = "open",
    }
end

-- Returns the transform of the head for a pose: the head turned by head_turn about the neck and moved by
-- head_x and head_y, plus `drop` (how far the head sinks in sleep). Use head_point on it.
function pose.make_head(p, drop)
    return {
        cos = math.cos(p.head_turn), sin = math.sin(p.head_turn),
        dx = p.head_x, dy = drop + p.head_y,
    }
end

-- Returns where the point (x, y) of the head (in the coordinates of the unicorn that stands still) is now,
-- for a transform made by make_head.
function pose.head_point(head, x, y)
    local rx, ry = x - pose.HEAD_PIVOT_X, y - pose.HEAD_PIVOT_Y

    return pose.HEAD_PIVOT_X + rx * head.cos - ry * head.sin + head.dx,
           pose.HEAD_PIVOT_Y + rx * head.sin + ry * head.cos + head.dy
end

return pose
