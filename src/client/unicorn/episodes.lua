-- The little scenes of the awake unicorn (client side): instead of rocking, it now and then does something
-- of its own -- grazes, thinks of a rainbow, plays with a butterfly, sniffs a flower or draws a card suit in
-- the air with its horn (a different suit each time, in random order). When the player takes too long it
-- drops all that and watches an hourglass of sparkles run out instead (see `worry` of update).
-- A scene (episode) is played, then the unicorn just stands for a moment, then the next one, picked at
-- random from a shuffled bag so that every scene comes before any repeats. The scheduler keeps the pose
-- (client/unicorn/pose.lua), the things around the unicorn (client/unicorn/props.lua) and the flying
-- specks; client/unicorn/unicorn.lua draws them. Nothing here touches love.graphics.

local pose = require "client/unicorn/pose"
local props = require "client/unicorn/props"

local episodes = {}

-- Seconds: how long the unicorn stands after waking up before its first scene, the shortest and the longest
-- stand between two scenes, how long a scene takes to fade in and out, and how long a blink lasts.
local FIRST_DELAY = 1.5
local GAP_MIN = 1.2
local GAP_MAX = 3.0
local EDGE = 0.3
local BLINK_LENGTH = 0.12

-- Seconds between two blinks (shortest, longest).
local BLINK_MIN = 2.5
local BLINK_MAX = 5

-- How fast the worry about the time comes and goes (the share of the change per second), and how long the
-- unicorn stands after the worry before its next scene (seconds).
local WORRY_SPEED = 3
local WORRY_PAUSE = 1.5

-- How awake the unicorn must be (0..1) for a scene to go on, and how many flying specks there may be.
local AWAKE_MIN = 0.95
local MAX_PARTICLES = 80

-- How fast the specks fall (pixels per second squared; negative rises), by kind.
local GRAVITY = {glitter = 14, grass = 14, heart = -3, star = 0}

-- Returns x kept between 0 and 1.
local function clamp01(x)
    return math.max(0, math.min(1, x))
end

-- Returns a smooth rise from 0 at time a to 1 at time b.
local function ramp(t, a, b)
    local x = clamp01((t - a) / (b - a))

    return x * x * (3 - 2 * x)
end

-- Returns 0 before a, rising to 1 at b, 1 until c, falling to 0 at d.
local function bump(t, a, b, c, d)
    return ramp(t, a, b) * (1 - ramp(t, c, d))
end

-- Returns a random number between a and b.
local function random_between(a, b)
    return a + math.random() * (b - a)
end

-- Adds a thing (see client/unicorn/props.lua) to those drawn this frame.
local function add_prop(scheduler, item)
    table.insert(scheduler.props, item)
end

-- Sends a flying speck of the given kind from (x, y) with the speed (vx, vy) pixels per second, for `life`
-- seconds; `color` picks one of the glitter colours (1..4).
local function emit(scheduler, kind, x, y, vx, vy, life, color)
    if #scheduler.particles >= MAX_PARTICLES then return end

    table.insert(scheduler.particles, {
        kind = kind, x = x, y = y, vx = vx, vy = vy, life = life, age = 0, color = color or math.random(4),
    })
end

-- Sends a glitter speck from (x0, y0) to (x1, y1) along a curl, arriving after `life` seconds.
local function emit_flight(scheduler, x0, y0, x1, y1, life)
    if #scheduler.particles >= MAX_PARTICLES then return end

    table.insert(scheduler.particles, {
        kind = "glitter", x = x0, y = y0, vx = 0, vy = 0, life = life, age = 0, color = math.random(4),
        flight = {x0 = x0, y0 = y0, x1 = x1, y1 = y1, curl = random_between(-3, 3)},
    })
end

-- Returns where the muzzle of the unicorn is for the pose, as x, y.
local function get_muzzle(p)
    return pose.head_point(pose.make_head(p, 0), 4, 16)
end

-- Returns where the tip of the horn is for the pose, as x, y.
local function get_horn_tip(p)
    return pose.head_point(pose.make_head(p, 0), 7.5, 0.5)
end

-- Returns how big the thought bubble is (0..1) at time t of a scene that lasts `length` seconds.
local function get_bubble_size(t, length)
    return ramp(t, 0.2, 0.8) * (1 - ramp(t, length - 0.3, length))
end

-- ---------------------------------------------------------------------------------------------------
-- The scenes. Each one fills the pose `p` for the time `t` (seconds since it began; `dt` is the frame),
-- adds its things with add_prop, sends specks with emit and keeps what it must remember in `mem`.
-- ---------------------------------------------------------------------------------------------------

-- Seconds the scenes last.
local GRAZE_LENGTH = 4.6
local RAINBOW_LENGTH = 5.0
local BUTTERFLY_LENGTH = 5.8
local FLOWER_LENGTH = 5.2
local WAND_LENGTH = 4.6

-- Grazing: the head goes down to the ground, the unicorn chews the grass (bits of it fly off) and lifts its
-- head with a blade in its mouth.
local function run_graze(scheduler, t, dt, p, mem)
    local down = bump(t, 0, 0.9, GRAZE_LENGTH - 0.9, GRAZE_LENGTH - 0.1)
    local chewing = bump(t, 1.0, 1.2, GRAZE_LENGTH - 1.6, GRAZE_LENGTH - 1.3)
    local beat = math.sin(t * 13)

    p.head_turn = -1.0 * down + 0.07 * beat * chewing
    p.head_y = 16 * down + 0.8 * beat * chewing
    p.head_x = -1 * down
    p.ear = 0.3 * down
    p.mouth = chewing * (0.5 + 0.5 * math.sin(t * 13 + 1))
    p.grass = ramp(t, 1.3, 1.4) * (1 - ramp(t, GRAZE_LENGTH - 0.9, GRAZE_LENGTH - 0.5))
    p.eye = down > 0.5 and "happy" or "open"
    p.tail_wave = 0.5 * math.sin(t * 2) ^ 2

    local eaten = clamp01((t - 1.2) / (GRAZE_LENGTH - 2.4))
    local grown = ramp(t, 0, 0.6) * (1 - 0.75 * eaten)
    add_prop(scheduler, {kind = "grass", height = grown * (1 - ramp(t, GRAZE_LENGTH - 0.4, GRAZE_LENGTH))})

    if chewing > 0.5 then
        mem.bit = (mem.bit or 0) + dt
        if mem.bit > 0.3 then
            local x, y = get_muzzle(p)
            mem.bit = 0
            emit(scheduler, "grass", x, y, random_between(-6, -2), random_between(-10, -5), 0.6)
        end
    end
end

-- A rainbow in a thought bubble: the head is lifted a little, the arcs are drawn one after another and
-- stars twinkle when the rainbow is done.
local function run_rainbow(scheduler, t, dt, p, mem)
    local up = bump(t, 0, 0.6, RAINBOW_LENGTH - 0.6, RAINBOW_LENGTH)

    p.head_turn = 0.22 * up
    p.head_y = -1 * up
    p.tail_wave = 0.6 * up
    p.eye = (t > 2.6 and t < RAINBOW_LENGTH - 0.4) and "happy" or "open"

    local size = get_bubble_size(t, RAINBOW_LENGTH)
    add_prop(scheduler, {kind = "bubble", icon = "rainbow", size = size, value = ramp(t, 0.9, 2.7)})

    if t > 2.7 and not mem.done then
        mem.done = true
        for _ = 1, 6 do
            local x, y = random_between(29, 43), random_between(3, 11)
            emit(scheduler, "star", x, y, 0, random_between(-2, 0), 0.9)
        end
    end
end

-- A butterfly: it flies in a figure of eight in front of the unicorn, which follows it with its head, then it
-- settles on the tip of the horn and flies away.
local function run_butterfly(scheduler, t, dt, p, mem)
    local fly_x, fly_y = -2 + 5 * math.sin(math.min(t, 3.6) * 1.4), 5 + 3.5 * math.sin(math.min(t, 3.6) * 2.8)
    local x, y, is_open
    local resting = ramp(t, 3.6, 4.6) * (1 - ramp(t, 5.0, 5.4))

    if t < 3.6 then
        p.head_turn = math.max(-0.2, math.min(0.2, (6 - fly_y) * 0.06))
        p.head_x = (fly_x + 2) * 0.2
        p.eye = "open"
    else
        p.head_turn = 0.15 * resting
        p.eye = resting > 0.5 and "wide" or "happy"
    end
    local tip_x, tip_y = get_horn_tip(p)
    tip_y = tip_y - 0.6

    if t < 3.6 then
        x, y = fly_x, fly_y
    elseif t < 4.6 then
        local u = ramp(t, 3.6, 4.6)
        x, y = fly_x + (tip_x - fly_x) * u, fly_y + (tip_y - fly_y) * u
    elseif t < 5.2 then
        x, y = tip_x, tip_y
    else
        local u = (t - 5.2) / 0.6
        x, y = tip_x + 5 * u, tip_y - 5 * u * u
    end
    is_open = math.sin(t * (t < 4.6 and 38 or 9)) > 0

    if t > 0.3 and t < BUTTERFLY_LENGTH - 0.05 then
        if not mem.appeared then
            mem.appeared = true
            for _ = 1, 3 do
                emit(scheduler, "star", x + random_between(-2, 2), y + random_between(-2, 2), 0, 0, 0.7)
            end
        end
        add_prop(scheduler, {kind = "butterfly", x = x, y = y, open = is_open})
    end
    if t > 5.6 and not mem.left then
        mem.left = true
        for _ = 1, 4 do
            emit(scheduler, "star", x + random_between(-2, 2), y + random_between(-1, 3), 0, 0, 0.7)
        end
    end
    p.tail_wave = 0.4
end

-- Sniffing a flower: it grows from the ground, the unicorn bends down to it with its eyes shut and sniffs,
-- and a heart floats up.
local function run_flower(scheduler, t, dt, p, mem)
    local stem = ramp(t, 0, 1.0) * (1 - ramp(t, FLOWER_LENGTH - 0.5, FLOWER_LENGTH))
    local bloom = ramp(t, 1.0, 1.6) * (1 - ramp(t, FLOWER_LENGTH - 0.7, FLOWER_LENGTH - 0.4))
    local down = bump(t, 1.4, 2.4, FLOWER_LENGTH - 1.2, FLOWER_LENGTH - 0.4)
    local sniffing = bump(t, 2.5, 2.7, 3.9, 4.1)

    p.head_turn = -0.7 * down
    p.head_y = 13 * down + 0.7 * math.sin(t * 9) * sniffing
    p.head_x = -1 * down
    p.eye = down > 0.5 and "happy" or "open"
    p.tail_wave = 0.4

    local sway = math.floor(math.sin(t * 9) * sniffing + 0.5)
    add_prop(scheduler, {kind = "flower", stem = stem, bloom = bloom, sway = sway})

    if t > 4.0 and not mem.hearts then
        mem.hearts = true
        emit(scheduler, "heart", 5, 14, -1, -6, 1.3)
        emit(scheduler, "heart", 9, 12, 1, -5, 1.3)
    end
end

-- Draws a card suit in the air with the horn: the unicorn shakes its head, the tip of the horn lights up and
-- glitter flies from it to one cell of the suit after another until the picture is whole; then it bursts
-- into glitter. `mem.suit` is the suit of this scene (picked when it started).
local function run_wand(scheduler, t, dt, p, mem)
    local shaking = bump(t, 0.1, 0.3, 0.6, 0.8)
    local raised = bump(t, 0.8, 1.1, 3.5, 3.9)

    p.head_turn = 0.15 * math.sin(t * 25) * shaking + 0.22 * raised
    p.head_y = -1 * raised
    p.horn_glow = raised
    p.eye = raised > 0.5 and "happy" or "open"
    p.tail_wave = 1 * raised

    if mem.cells == nil then
        mem.cells = props.get_suit_cells(mem.suit)
        local order = {}
        for i = 1, #mem.cells do order[i] = i end
        for i = #order, 2, -1 do
            local j = math.random(i)
            order[i], order[j] = order[j], order[i]
        end
        for rank, index in ipairs(order) do
            mem.cells[index].arrive = 0.9 + (rank - 1) * (1.2 / #order) + 0.35
            mem.cells[index].leave = mem.cells[index].arrive - 0.35
            mem.cells[index].visible = false
        end
    end

    if t > 0.85 and not mem.spark then
        mem.spark = true
        local x, y = get_horn_tip(p)
        emit(scheduler, "star", x, y - 1, 0, 0, 0.6)
    end

    for _, cell in ipairs(mem.cells) do
        if not cell.sent and t >= cell.leave then
            cell.sent = true
            local x, y = get_horn_tip(p)
            emit_flight(scheduler, x, y, cell.x, cell.y, 0.35)
        end
        cell.visible = t >= cell.arrive and t < WAND_LENGTH - 0.9
    end
    add_prop(scheduler, {kind = "suit", suit = mem.suit, cells = mem.cells})

    if t >= WAND_LENGTH - 0.9 and not mem.burst then
        mem.burst = true
        local x, y = props.get_suit_centre()
        for _ = 1, 14 do
            emit(scheduler, "glitter", x + random_between(-3, 3), y + random_between(-3, 3),
                 random_between(-9, 9), random_between(-9, 3), random_between(0.5, 0.9))
        end
    end
end

-- The scenes, in the order of the bag: {name, length in seconds, function}.
local SCENES = {
    {name = "graze", length = GRAZE_LENGTH, run = run_graze},
    {name = "rainbow", length = RAINBOW_LENGTH, run = run_rainbow},
    {name = "butterfly", length = BUTTERFLY_LENGTH, run = run_butterfly},
    {name = "flower", length = FLOWER_LENGTH, run = run_flower},
    {name = "wand", length = WAND_LENGTH, run = run_wand},
}

-- Returns the names of the scenes.
function episodes.get_names()
    local names = {}

    for _, scene in ipairs(SCENES) do table.insert(names, scene.name) end

    return names
end

-- Returns the next item of a bag: when `bag.items` is empty it is filled from `all` and shuffled, so every
-- item comes once before any comes again, and the first of a new bag is never the one that came last.
local function draw_from_bag(bag, all)
    if #bag.items == 0 then
        for i, item in ipairs(all) do bag.items[i] = item end
        for i = #bag.items, 2, -1 do
            local j = math.random(i)
            bag.items[i], bag.items[j] = bag.items[j], bag.items[i]
        end
        if #bag.items > 1 and bag.items[#bag.items] == bag.last then
            bag.items[#bag.items], bag.items[1] = bag.items[1], bag.items[#bag.items]
        end
    end

    bag.last = table.remove(bag.items)

    return bag.last
end

-- Returns the scene called `name`.
local function find_scene(name)
    for _, scene in ipairs(SCENES) do
        if scene.name == name then return scene end
    end
end

-- Creates a scheduler: nothing is going on, the unicorn waits for FIRST_DELAY seconds before the first scene.
-- It keeps `pose` (what the unicorn does now), `props` (the things around it), `particles` (the specks),
-- `fade` (how strongly the scene shows, 0..1) and `time`.
function episodes.create()
    return {
        time = 0, gap = FIRST_DELAY, current = nil, pose = pose.new(), props = {}, particles = {}, fade = 0,
        bag = {items = {}}, suit_bag = {items = {}}, blink = 0, worry_amount = 0,
        blink_in = random_between(BLINK_MIN, BLINK_MAX),
    }
end

-- Starts the scene called `name` at once (instead of the next one of the bag).
function episodes.start(scheduler, name)
    local scene = find_scene(name)
    local mem = {}

    if name == "wand" then mem.suit = draw_from_bag(scheduler.suit_bag, props.SUIT_NAMES) end

    scheduler.current = {scene = scene, t = 0, memory = mem}
end

-- Moves the specks on by dt seconds and drops the ones that are over.
local function update_particles(scheduler, dt)
    for i = #scheduler.particles, 1, -1 do
        local p = scheduler.particles[i]

        p.age = p.age + dt
        if p.age >= p.life then
            table.remove(scheduler.particles, i)
        elseif p.flight ~= nil then
            local f, u = p.flight, p.age / p.life
            local dx, dy = f.x1 - f.x0, f.y1 - f.y0
            local length = math.max(0.001, math.sqrt(dx * dx + dy * dy))
            local curl = math.sin(u * math.pi) * f.curl

            p.x = f.x0 + dx * u - dy / length * curl
            p.y = f.y0 + dy * u + dx / length * curl
        else
            p.x = p.x + p.vx * dt
            p.y = p.y + p.vy * dt
            p.vy = p.vy + (GRAVITY[p.kind] or 0) * dt
        end
    end
end

-- Updates the blinking: the eye is shut for BLINK_LENGTH seconds every few seconds.
local function update_blink(scheduler, dt)
    if scheduler.blink > 0 then
        scheduler.blink = scheduler.blink - dt
        return
    end

    scheduler.blink_in = scheduler.blink_in - dt
    if scheduler.blink_in <= 0 then
        scheduler.blink = BLINK_LENGTH
        scheduler.blink_in = random_between(BLINK_MIN, BLINK_MAX)
    end
end

-- Scales the numbers of the pose `p` by `w` and puts them in a new pose; the eye of the scene shows while
-- it is mostly there (w >= 0.5).
local function scale_pose(p, w)
    local result = pose.new()

    for key, value in pairs(p) do
        if type(value) == "number" then result[key] = value * w end
    end
    if w >= 0.5 then result.eye = p.eye end

    return result
end

-- Returns the pose of the unicorn that watches the hourglass run out (all numbers for the full worry): the
-- head stays as it is, the ear goes back, the tail gets restless and, near the end, the eyes are wide, all
-- growing with the `worry` (0..1); the horn pulses with the falling sand. `time` is the time of the
-- scheduler.
local function get_worry_pose(worry, time)
    local p = pose.new()

    p.ear = 0.5 * worry
    p.tail_wave = 0.3 + 0.7 * worry
    p.horn_glow = 0.35 * (0.5 + 0.5 * math.sin(time * 5))
    p.eye = worry > 0.7 and "wide" or "open"

    return p
end

-- Moves the scheduler on by dt seconds. `awake` (0..1) is how awake the unicorn is: asleep, nothing goes on
-- and the next scene waits FIRST_DELAY seconds after it wakes up. `worry` (0..1) is more than 0 while the
-- player is taking too long: the scene stops, the unicorn watches an hourglass of sparkles run out (the sand
-- runs with the worry) and when the worry is over it waits WORRY_PAUSE seconds before its next scene.
-- Afterwards scheduler.pose, props, particles and fade tell what to draw.
function episodes.update(scheduler, dt, awake, worry)
    scheduler.time = scheduler.time + dt
    update_particles(scheduler, dt)
    scheduler.props = {}

    if awake < AWAKE_MIN then
        scheduler.current = nil
        scheduler.gap = FIRST_DELAY
        scheduler.pose = pose.new()
        scheduler.fade = 0
        scheduler.worry_amount = 0
        return
    end

    update_blink(scheduler, dt)

    local is_worried = (worry or 0) > 0
    local target = is_worried and 1 or 0
    local step = WORRY_SPEED * dt
    local change = target - scheduler.worry_amount
    scheduler.worry_amount = scheduler.worry_amount + math.max(-step, math.min(step, change))
    if is_worried then
        scheduler.current = nil
        scheduler.gap = WORRY_PAUSE
    end

    if scheduler.worry_amount > 0 then
        local amount = ramp(scheduler.worry_amount, 0, 1)

        scheduler.pose = scale_pose(get_worry_pose(worry or 0, scheduler.time), amount)
        scheduler.fade = amount
        add_prop(scheduler, {
            kind = "bubble", icon = "hourglass", size = amount, progress = worry or 0, time = scheduler.time,
        })
        return
    end

    if scheduler.current == nil then
        scheduler.gap = scheduler.gap - dt
        if scheduler.gap <= 0 then
            episodes.start(scheduler, draw_from_bag(scheduler.bag, episodes.get_names()))
        end
    end

    local scene_pose = pose.new()
    local w = 0

    if scheduler.current ~= nil then
        local current = scheduler.current

        current.t = current.t + dt
        w = clamp01(math.min(current.t / EDGE, (current.scene.length - current.t) / EDGE))
        current.scene.run(scheduler, current.t, dt, scene_pose, current.memory)

        if current.t >= current.scene.length then
            scheduler.current = nil
            scheduler.gap = random_between(GAP_MIN, GAP_MAX)
            scheduler.props = {}
        end
    end

    scheduler.pose = scale_pose(scene_pose, w)
    scheduler.fade = w
    if scheduler.blink > 0 and scheduler.pose.eye == "open" then scheduler.pose.eye = "shut" end
end

return episodes
