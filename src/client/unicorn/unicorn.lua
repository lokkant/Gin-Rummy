-- A pink and violet pixel-art unicorn on the table (client side), in the place of the eye of the horror
-- atmosphere and the lamp of the standard one. In the player's turn it is awake: it stands, its eye is open,
-- its mane and tail flow, little stars twinkle around it, and now and then it does something of its own (a
-- scene from client/unicorn/episodes.lua: grazes, thinks of a rainbow, ...) or, when the player takes too
-- long, watches an hourglass of sparkles run out; in the opponent's turn it
-- sleeps: it stands still with its head lowered, its eye shut and a few sleepy z's rising. The change between
-- the two is smooth. The picture is drawn pixel by pixel into a small image every frame (the unicorn has no
-- sprite file) from a pose (client/unicorn/pose.lua), with a dark outline around everything, and drawn
-- enlarged with the nearest filter, like the card art. It faces left, towards the middle of the table. Used
-- by client/hud.lua and scenes/layoff_scene.lua.

local love = require "love"
local episodes = require "client/unicorn/episodes"
local pose = require "client/unicorn/pose"
local props = require "client/unicorn/props"

local unicorn = {}

-- Size of the image in its own pixels: the unicorn itself takes 52 x 46 of them, and there is a margin
-- (OFFSET_X pixels on the left, OFFSET_Y on the top, more on the right) for what flies in front of and
-- above it, wide enough for the butterfly with its wings and for the tail when it waves most. The
-- coordinates of the drawing code are those of the unicorn; the offsets are added when a pixel is stored.
local WIDTH = 74
local HEIGHT = 54
local OFFSET_X = 12
local OFFSET_Y = 8

-- The height of the unicorn itself, the row of the hooves' lower edge, and the column of the middle of the
-- unicorn (all in the coordinates of the unicorn).
local UNICORN_HEIGHT = 46
local GROUND_Y = 44
local MIDDLE_X = 26

-- How fast the unicorn wakes up and falls asleep (the share of the change per second).
local WAKE_SPEED = 2.5

-- How far (in pixels of the picture) the head sinks when the unicorn sleeps.
local SLEEP_HEAD_DROP = 4

-- How many screen pixels the unicorn's pixel is, as a multiple of the pixel of the eye of the horror
-- atmosphere (see get_pixel_size). The unicorn is the centrepiece of the table and should be well seen.
local SIZE_FACTOR = 2.2

-- Colours (RGB 0..1).
local BODY_LIGHT = {1.0, 0.89, 0.96}
local BODY_SHADE = {0.86, 0.7, 0.93}
local FAR_LEG = {0.8, 0.64, 0.88}
local HOOF = {0.6, 0.42, 0.78}
local OUTLINE = {0.4, 0.18, 0.55}
local MANE_COLORS = {{0.66, 0.36, 0.9}, {1.0, 0.45, 0.78}, {0.98, 0.76, 0.93}}
local HORN_GOLD = {1.0, 0.85, 0.38}
local HORN_WHITE = {1.0, 0.97, 0.88}
local HORN_GLOW = {1.0, 1.0, 0.55}
local EYE = {0.22, 0.08, 0.32}
local MUZZLE = {1.0, 0.8, 0.9}
local EAR_INSIDE = {1.0, 0.6, 0.8}
local SPARKLE = {1.0, 0.95, 0.7}
local SLEEPY = {0.75, 0.6, 0.98}
local MOUTH = {0.45, 0.12, 0.3}
local GRASS = {0.45, 0.85, 0.4}
local THIGH_STAR = {0.62, 0.32, 0.88}
local THIGH_STAR_HEART = {1.0, 0.45, 0.78}

-- The centres of the three little stars on the hind thigh.
local THIGH_STARS = {{35, 24}, {39, 24}, {37, 28}}

-- Where the little stars twinkle ({x, y, phase}) and where the sleepy z's start ({x, y, phase}).
local SPARKLES = {{4, 5, 0}, {47, 8, 1.7}, {49, 33, 3.1}, {3, 30, 4.4}, {26, 2, 5.6}}
local SLEEP_ZS = {{3, 4, 0}, {8, 0, 2}}

-- The picture buffers (made once) and the pixels painted in the current frame: filled[i] tells whether
-- the pixel i (row after row, from 1) is painted, red, green and blue its colour.
local image_data
local image
local filled, red, green, blue = {}, {}, {}, {}

-- The transform of the head while the head is painted (see pose.make_head), or nil for everything else.
local head

-- Returns the colour between a and b, `amount` of the way (0 = a, 1 = b), as r, g, b.
local function mix(a, b, amount)
    return a[1] + (b[1] - a[1]) * amount, a[2] + (b[2] - a[2]) * amount, a[3] + (b[3] - a[3]) * amount
end

-- Makes the picture buffers (once).
local function prepare()
    if image_data ~= nil then return end

    image_data = love.image.newImageData(WIDTH, HEIGHT)
    image = love.graphics.newImage(image_data)
    image:setFilter("nearest", "nearest")
end

-- Empties the painted pixels.
local function clear()
    for i = 1, WIDTH * HEIGHT do filled[i] = false end
end

-- Paints the pixel at (x, y) of the picture (a whole pixel of the image, margin included; one outside the
-- image is ignored) with a colour.
local function put_image_pixel(x, y, r, g, b)
    if x < 0 or y < 0 or x >= WIDTH or y >= HEIGHT then return end

    local i = y * WIDTH + x + 1
    filled[i], red[i], green[i], blue[i] = true, r, g, b
end

-- Returns where the point (x, y) of the head is now (the head is turned and moved), or the point itself
-- while the head is not painted.
local function to_world(x, y)
    if head == nil then return x, y end

    return pose.head_point(head, x, y)
end

-- Returns the point of the head that is at (x, y) now: the inverse of to_world.
local function to_head(x, y)
    local rx, ry = x - pose.HEAD_PIVOT_X - head.dx, y - pose.HEAD_PIVOT_Y - head.dy

    return pose.HEAD_PIVOT_X + rx * head.cos + ry * head.sin,
           pose.HEAD_PIVOT_Y - rx * head.sin + ry * head.cos
end

-- Paints the pixel at (x, y) (rounded to a whole pixel; one outside the picture is ignored) with a colour.
-- A point of the head is moved with the head.
local function put(x, y, r, g, b)
    x, y = to_world(x, y)
    put_image_pixel(math.floor(x + 0.5) + OFFSET_X, math.floor(y + 0.5) + OFFSET_Y, r, g, b)
end

-- Paints every pixel for which `inside(x, y)` is true within the box x1..x2, y1..y2 with the colour that
-- `color(x, y)` returns (r, g, b). While the head is painted the box and the tests are those of the head
-- and the result is turned with it.
local function paint(x1, y1, x2, y2, inside, color)
    if head ~= nil then
        local low_x, low_y, high_x, high_y = math.huge, math.huge, -math.huge, -math.huge

        for _, corner in ipairs({{x1, y1}, {x2, y1}, {x1, y2}, {x2, y2}}) do
            local x, y = to_world(corner[1], corner[2])
            low_x, low_y = math.min(low_x, x), math.min(low_y, y)
            high_x, high_y = math.max(high_x, x), math.max(high_y, y)
        end
        for y = math.floor(low_y), math.ceil(high_y) do
            for x = math.floor(low_x), math.ceil(high_x) do
                local hx, hy = to_head(x, y)
                local is_in_box = hx >= x1 - 0.5 and hx <= x2 + 0.5 and hy >= y1 - 0.5 and hy <= y2 + 0.5
                if is_in_box and inside(hx, hy) then
                    put_image_pixel(x + OFFSET_X, y + OFFSET_Y, color(hx, hy))
                end
            end
        end
        return
    end

    for y = math.floor(y1), math.ceil(y2) do
        for x = math.floor(x1), math.ceil(x2) do
            if inside(x, y) then put_image_pixel(x + OFFSET_X, y + OFFSET_Y, color(x, y)) end
        end
    end
end

-- Paints an ellipse with its centre at (cx, cy) and radii rx, ry.
local function ellipse(cx, cy, rx, ry, color)
    paint(cx - rx, cy - ry, cx + rx, cy + ry, function(x, y)
        return ((x - cx) / rx) ^ 2 + ((y - cy) / ry) ^ 2 <= 1
    end, color)
end

-- Paints a thick line from (x1, y1) to (x2, y2): every pixel closer than `radius` to it.
local function capsule(x1, y1, x2, y2, radius, color)
    local dx, dy = x2 - x1, y2 - y1
    local length_squared = dx * dx + dy * dy

    paint(math.min(x1, x2) - radius, math.min(y1, y2) - radius, math.max(x1, x2) + radius,
          math.max(y1, y2) + radius, function(x, y)
        local t = 0
        if length_squared > 0 then
            t = math.max(0, math.min(1, ((x - x1) * dx + (y - y1) * dy) / length_squared))
        end
        local nearest_x, nearest_y = x1 + dx * t, y1 + dy * t
        return (x - nearest_x) ^ 2 + (y - nearest_y) ^ 2 <= radius * radius
    end, color)
end

-- Returns which side of the line from p1 to p2 the point (x, y) lies on (positive, zero or negative).
local function get_side(p1, p2, x, y)
    return (x - p2[1]) * (p1[2] - p2[2]) - (p1[1] - p2[1]) * (y - p2[2])
end

-- True when the point (x, y) is inside (or on the edge of) the triangle with the corners a, b and c.
local function is_in_triangle(a, b, c, x, y)
    local d1, d2, d3 = get_side(a, b, x, y), get_side(b, c, x, y), get_side(c, a, x, y)
    local has_negative = d1 < 0 or d2 < 0 or d3 < 0
    local has_positive = d1 > 0 or d2 > 0 or d3 > 0

    return not (has_negative and has_positive)
end

-- Paints a triangle with the corners a, b and c (each {x, y}).
local function triangle(a, b, c, color)
    paint(math.min(a[1], b[1], c[1]), math.min(a[2], b[2], c[2]), math.max(a[1], b[1], c[1]),
          math.max(a[2], b[2], c[2]), function(x, y) return is_in_triangle(a, b, c, x, y) end, color)
end

-- Returns a colour function (for paint) that gives everywhere the colour c = {r, g, b}.
local function flat(c)
    return function() return c[1], c[2], c[3] end
end

-- Paints a flowing band of round tufts from (x1, y1) to (x2, y2): `count` tufts of radius from
-- radius_start to radius_end, each moved sideways by a wave (the mane and the tail), in the colours of
-- MANE_COLORS two tufts at a time.
local function flowing_band(x1, y1, x2, y2, count, radius_start, radius_end, wave, time, side_x, side_y)
    for i = 0, count - 1 do
        local t = i / (count - 1)
        local sway = math.sin(time * 3 + t * 5) * wave * (0.3 + t)
        local cx = x1 + (x2 - x1) * t + side_x * sway
        local cy = y1 + (y2 - y1) * t + side_y * sway
        local c = MANE_COLORS[math.floor(i / 2) % #MANE_COLORS + 1]
        local radius = radius_start + (radius_end - radius_start) * t

        ellipse(cx, cy, radius, radius, flat(c))
    end
end

-- The colour of the body at the row y: light on top, shaded below.
local function body_color(_, y)
    return mix(BODY_LIGHT, BODY_SHADE, math.max(0, math.min(1, (y - 19) / 14)))
end

-- Returns true for every pixel (a test for paint that accepts everything in the box).
local function always()
    return true
end

-- Paints the leg at column x, from the body down to the hoof; `near` for the legs on the near side. The hoof
-- is painted by paint_hoof.
local function paint_leg(x, near)
    local color = flat(FAR_LEG)

    if near then
        color = function(_, y) return mix(BODY_LIGHT, BODY_SHADE, (y - 28) / 14) end
    end
    capsule(x, 30, x, 42, near and 1.7 or 1.6, color)
end

-- Paints the hoof of the leg at column x.
local function paint_hoof(x)
    paint(x - 2, 41, x + 2, GROUND_Y - 1, always, flat(HOOF))
end

-- Paints the three little stars on the hind thigh: each a plus of five pixels, pink in the middle.
local function paint_thigh_stars()
    for _, star in ipairs(THIGH_STARS) do
        for _, cell in ipairs({{-1, 0}, {1, 0}, {0, -1}, {0, 1}}) do
            put(star[1] + cell[1], star[2] + cell[2], THIGH_STAR[1], THIGH_STAR[2], THIGH_STAR[3])
        end
        put(star[1], star[2], THIGH_STAR_HEART[1], THIGH_STAR_HEART[2], THIGH_STAR_HEART[3])
    end
end

-- Paints the eye of the head, in the way the pose says ("open", "shut", "happy" or "wide").
local function paint_eye(kind)
    if kind == "open" then
        put(9, 11, EYE[1], EYE[2], EYE[3])
        put(9, 12, EYE[1], EYE[2], EYE[3])
        put(10, 11, 1, 1, 1)
    elseif kind == "wide" then
        for y = 10, 12 do put(9, y, EYE[1], EYE[2], EYE[3]) end
        put(10, 10, 1, 1, 1)
        put(10, 11, 1, 1, 1)
    elseif kind == "happy" then
        put(8, 12, EYE[1], EYE[2], EYE[3])
        put(9, 11, EYE[1], EYE[2], EYE[3])
        put(10, 12, EYE[1], EYE[2], EYE[3])
    else
        put(8, 12, EYE[1], EYE[2], EYE[3])
        put(9, 12.4, EYE[1], EYE[2], EYE[3])
        put(10, 12, EYE[1], EYE[2], EYE[3])
    end
end

-- Paints the open mouth and the blade of grass of the head, as far as the pose says.
local function paint_mouth(p)
    if p.mouth > 0.3 then
        for x = 3, 6 do put(x, 15, MOUTH[1], MOUTH[2], MOUTH[3]) end
    end
    if p.mouth > 0.7 then
        for x = 4, 6 do put(x, 16, MOUTH[1], MOUTH[2], MOUTH[3]) end
    end
    if p.grass > 0.5 then
        put(2, 15, GRASS[1], GRASS[2], GRASS[3])
        put(1, 16, GRASS[1], GRASS[2], GRASS[3])
        put(0, 16, GRASS[1], GRASS[2], GRASS[3])
    end
end

-- Paints the ear and the horn of the head: the ear is laid back by `ear` (0..1) and the horn shines gold
-- brighter by `glow` (0..1).
local function paint_ear_and_horn(ear, glow)
    local tip_x, tip_y = 16.5 + 3 * ear, 4 + 3 * ear
    local inside_x, inside_y = 16.2 + 2 * ear, 6 + 2.2 * ear

    triangle({13, 9}, {tip_x, tip_y}, {17, 10}, flat(BODY_LIGHT))
    triangle({14.2, 9}, {inside_x, inside_y}, {16.4, 9.6}, flat(EAR_INSIDE))

    local base_left, base_right, tip = {8.5, 8.5}, {13, 9}, {7.5, 0.5}
    paint(6, 0, 14, 10, function(x, y)
        return is_in_triangle(base_left, base_right, tip, x, y)
    end, function(x, y)
        local stripe = math.floor((9 - y + (x - 9) * 0.6) / 1.6)
        local c = stripe % 2 == 0 and HORN_GOLD or HORN_WHITE

        return mix(c, HORN_GLOW, glow)
    end)
end

-- Paints the whole unicorn for `awake` (0 = sound asleep .. 1 = awake) at `time` into the painted pixels,
-- in the pose `p` (see client/unicorn/pose.lua).
local function draw_unicorn(awake, time, p)
    local drop = (1 - awake) * SLEEP_HEAD_DROP
    local liveliness = 0.4 + 0.6 * awake

    -- the tail, behind everything
    flowing_band(40, 24, 47, 38, 10, 2.8, 1.5, 2.2 * liveliness * (1 + p.tail_wave), time, 1, 0)

    -- the legs on the far side, then the body with the stars on its hind thigh
    paint_leg(18, false)
    paint_leg(35, false)
    ellipse(28, 26, 14, 8, body_color)
    paint_thigh_stars()

    -- the legs on the near side, with their hooves, then the hooves of the far legs
    for _, x in ipairs({22, 39}) do
        paint_leg(x, true)
        paint_hoof(x)
    end
    paint_hoof(18)
    paint_hoof(35)

    -- the neck, the mane that flows down it and the head (all of it follows the head)
    head = pose.make_head(p, drop)
    local neck_x, neck_y = to_world(14, 14)
    local mane_x, mane_y = to_world(15, 8)
    head = nil

    capsule(19, 22, neck_x, neck_y, 3.6, body_color)
    flowing_band(mane_x, mane_y, 21, 22, 9, 2.6, 2.2, 1.4 * liveliness, time, 1, 0)

    head = pose.make_head(p, drop)
    ellipse(11, 12, 5, 4, body_color)
    ellipse(6, 14, 3.4, 2.7, flat(MUZZLE))
    paint_ear_and_horn(p.ear, p.horn_glow)
    paint_eye(awake > 0.5 and p.eye or "shut")
    paint_mouth(p)
    put(11, 14, EAR_INSIDE[1], EAR_INSIDE[2], EAR_INSIDE[3])
    head = nil
end

-- Writes the painted pixels to the image: the outline round every painted pixel first (a pixel that is
-- not painted but touches one that is), then the colours. The result is in the image data.
local function write_pixels()
    for y = 0, HEIGHT - 1 do
        for x = 0, WIDTH - 1 do
            local i = y * WIDTH + x + 1

            if filled[i] then
                image_data:setPixel(x, y, red[i], green[i], blue[i], 1)
            elseif (x > 0 and filled[i - 1]) or (x < WIDTH - 1 and filled[i + 1]) or
                   (y > 0 and filled[i - WIDTH]) or (y < HEIGHT - 1 and filled[i + WIDTH]) then
                image_data:setPixel(x, y, OUTLINE[1], OUTLINE[2], OUTLINE[3], 1)
            else
                image_data:setPixel(x, y, 0, 0, 0, 0)
            end
        end
    end
end

-- Puts one pixel of the given colour and strength (0..1) at (x, y) of the unicorn's coordinates on the image
-- (after the outline): one outside the image is ignored.
local function plot(x, y, r, g, b, alpha)
    x, y = math.floor(x + 0.5) + OFFSET_X, math.floor(y + 0.5) + OFFSET_Y

    if alpha > 0.02 and x >= 0 and y >= 0 and x < WIDTH and y < HEIGHT then
        image_data:setPixel(x, y, r, g, b, alpha)
    end
end

-- Puts a plus-shaped twinkle (1 pixel in the middle, 4 round it) of the given strength (0..1) on the image.
local function twinkle(cx, cy, strength)
    if strength <= 0.05 then return end

    for _, offset in ipairs({{0, 0}, {1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
        local weight = (offset[1] == 0 and offset[2] == 0) and strength or strength * 0.55

        plot(cx + offset[1], cy + offset[2], SPARKLE[1], SPARKLE[2], SPARKLE[3], weight)
    end
end

-- Puts a small "z" (4 x 4 pixels) with its top left corner at (x, y) on the image, with the given strength.
local function sleepy_z(x, y, strength)
    if strength <= 0.05 or y < 0 then return end

    for _, cell in ipairs({{0, 0}, {1, 0}, {2, 0}, {3, 0}, {2, 1}, {1, 2}, {0, 3}, {1, 3}, {2, 3}, {3, 3}}) do
        plot(x + cell[1], y + cell[2], SLEEPY[1], SLEEPY[2], SLEEPY[3], strength)
    end
end

-- The painter that the things of a scene (client/unicorn/props.lua) are painted with.
local PROP_PAINTER = {put = put, ellipse = ellipse, flat = flat}

-- Creates the state of one unicorn: asleep at first. `awake` is how awake it is (0..1), `time` runs on for
-- the flowing, `scheduler` holds its scenes (client/unicorn/episodes.lua).
function unicorn.create()
    return {awake = 0, time = 0, scheduler = episodes.create()}
end

-- Moves the unicorn on for a frame of dt seconds: it wakes up while `is_awake` (the player's turn) and falls
-- asleep otherwise, smoothly; while it is awake its scenes go on. `worry` (0..1, default 0) is how long the
-- player has been taking: while it is more than 0 (the first stretch of the turn has passed, the glass has
-- not cracked yet) the unicorn drops its scenes and watches an hourglass of sparkles in a thought bubble run
-- out: the bigger the number, the more of the sand has run.
function unicorn.update(self, dt, is_awake, worry)
    self.time = self.time + dt

    if is_awake then
        self.awake = math.min(1, self.awake + WAKE_SPEED * dt)
    else
        self.awake = math.max(0, self.awake - WAKE_SPEED * dt)
    end

    episodes.update(self.scheduler, dt, self.awake, worry or 0)
end

-- Size of one pixel of the unicorn picture on the screen: a whole number, so the enlarged pixels stay
-- square and equally sized; it follows the window size like the cards do.
function unicorn.get_pixel_size()
    return math.max(1, math.floor(scale * SIZE_FACTOR + 0.5))
end

-- Draws the unicorn centred at (screen_x, screen_y); every pixel of it is pixel_size screen pixels wide.
function unicorn.draw(self, screen_x, screen_y, pixel_size)
    local scheduler = self.scheduler
    local p = scheduler.pose

    prepare()
    clear()
    draw_unicorn(self.awake, self.time, p)
    props.draw(scheduler.props, PROP_PAINTER)
    write_pixels()

    -- little stars while awake (they leave the room to a bubble or a suit), sleepy z's rising while asleep
    local sky = props.covers_sky(scheduler.props) and (1 - scheduler.fade) or 1
    for _, star in ipairs(SPARKLES) do
        twinkle(star[1], star[2], sky * self.awake * (0.5 + 0.5 * math.sin(self.time * 3 + star[3])))
    end
    for _, z in ipairs(SLEEP_ZS) do
        local rise = (self.time * 0.8 + z[3]) % 4
        local strength = (1 - self.awake) * math.min(1, (4 - rise) / 2)

        sleepy_z(z[1] + math.floor(rise), z[2] + math.floor(3 - rise), strength)
    end
    props.draw_particles(scheduler.particles, plot)

    image:replacePixels(image_data)

    local pivot_x, pivot_y = OFFSET_X + MIDDLE_X, OFFSET_Y + GROUND_Y + 1
    local bottom = screen_y + (UNICORN_HEIGHT / 2) * pixel_size

    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(image, screen_x, bottom - (UNICORN_HEIGHT - GROUND_Y - 1) * pixel_size, 0, pixel_size,
                       pixel_size, pivot_x, pivot_y)
end

return unicorn
