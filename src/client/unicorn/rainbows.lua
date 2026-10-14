-- The rainbows on the table of the unicorn atmosphere (client side): a few long pixel-art rainbows crawl over
-- the cloth like snakes. Each one comes out of one edge of the window, winds across it in a sine wave along a
-- line at 45 degrees, leaves by the other edge and is gone; after a pause the next one starts, on another
-- line. This module only works out where they are; client/felt.lua sends the numbers to the table shader
-- (shaders.lua), which paints them into the cloth under the vignette. The motion depends only on the time,
-- so nothing is kept.

local rainbows = {}

-- How many screen pixels the pixel of a rainbow is, as a multiple of the global `scale`.
local PIXEL_FACTOR = 3.0

-- The share of a snake's period in which it crawls (the rest of it the snake is not on the table).
local CRAWLING_SHARE = 0.8

-- The cosine (and the sine) of 45 degrees.
local DIAGONAL = math.sqrt(0.5)

-- The snakes, in the order they are added in: `period` seconds from the start of one crawl to the start of
-- the next, `offset` where in the period they are at time 0 (0..1), `length` of the snake (a share of the
-- diagonal of the window), `amplitude` how far it winds to each side (a share of the window height),
-- `wavelength` the length of one wave (a share of the diagonal) and `bands` the width of one of its four
-- colour bands (in rainbow pixels).
local SNAKES = {
    {period = 27, offset = 0.0, length = 0.42, amplitude = 0.05, wavelength = 0.30, bands = 2.5},
    {period = 33, offset = 0.4, length = 0.34, amplitude = 0.07, wavelength = 0.22, bands = 2.1},
    {period = 24, offset = 0.7, length = 0.48, amplitude = 0.04, wavelength = 0.38, bands = 2.8},
    {period = 30, offset = 0.2, length = 0.38, amplitude = 0.06, wavelength = 0.26, bands = 2.3},
    {period = 36, offset = 0.9, length = 0.30, amplitude = 0.05, wavelength = 0.20, bands = 2.0},
    {period = 29, offset = 0.55, length = 0.40, amplitude = 0.06, wavelength = 0.34, bands = 2.2},
    {period = 25, offset = 0.1, length = 0.36, amplitude = 0.05, wavelength = 0.24, bands = 2.6},
    {period = 34, offset = 0.8, length = 0.44, amplitude = 0.04, wavelength = 0.32, bands = 1.9},
}

-- The most snakes there can be (the table shader takes this many) and how many crawl over the table (the
-- first ones of the list; change it here, it is not a setting of the settings screen).
rainbows.MAX_COUNT = #SNAKES
rainbows.count = 8

-- Returns the size of one pixel of a rainbow on the screen: a whole number, so the pixels stay square.
function rainbows.get_pixel_size()
    return math.max(1, math.floor(scale * PIXEL_FACTOR + 0.5))
end

-- Returns a number from 0 up to (not including) 1 that depends only on the two numbers given: the same for
-- the same numbers, different for different ones, so a snake can have its own line in every crawl.
local function hash(a, b)
    local x = math.sin(a * 127.1 + b * 311.7) * 43758.5453

    return x - math.floor(x)
end

-- Returns the distances (along the direction dx, dy from the point cx, cy) at which that line enters and
-- leaves the window of width x height pixels, as first, last.
local function get_chord(cx, cy, dx, dy, width, height)
    local first, last = -math.huge, math.huge

    for _, axis in ipairs({{cx, dx, width}, {cy, dy, height}}) do
        local start, direction, extent = axis[1], axis[2], axis[3]
        local at_zero, at_extent = -start / direction, (extent - start) / direction

        first = math.max(first, math.min(at_zero, at_extent))
        last = math.min(last, math.max(at_zero, at_extent))
    end

    return first, last
end

-- Returns where the snakes are at `time` seconds in a window of width x height pixels, as three lists with
-- one entry per snake, for the table shader: {x, y, direction x, direction y} (a point of its line and the
-- direction it crawls in, at 45 degrees), {head, tail, amplitude, wave number} (head and tail are distances
-- along the line from that point; a snake that is not on the table has its tail after its head) and
-- {phase, width of a band in rainbow pixels}. Every crawl has its own line, direction and wave.
function rainbows.get_snakes(width, height, time)
    local pixel = rainbows.get_pixel_size()
    local diagonal = math.sqrt(width * width + height * height)
    local a, b, c = {}, {}, {}

    for i, snake in ipairs(SNAKES) do
        local cycles = time / snake.period + snake.offset
        local cycle = math.floor(cycles)
        local share = cycles - cycle

        local cx = (0.15 + 0.7 * hash(cycle, i * 3 + 1)) * width
        local cy = (0.15 + 0.7 * hash(cycle, i * 3 + 2)) * height
        local corner = math.floor(hash(cycle, i * 3 + 3) * 4)
        local dx = (corner % 2 == 0 and 1 or -1) * DIAGONAL
        local dy = (corner < 2 and 1 or -1) * DIAGONAL
        local amplitude = snake.amplitude * height
        local length = snake.length * diagonal
        local wave_number = 2 * math.pi / (snake.wavelength * diagonal)

        -- the snake starts with its head just outside the window and ends with its tail just outside it on
        -- the other side
        local margin = 2 * snake.bands * pixel + amplitude
        local first, last = get_chord(cx, cy, dx, dy, width, height)
        local start = first - margin
        local travel = (last + margin) - start + length
        local head, tail = 0, 1

        if share < CRAWLING_SHARE then
            head = start + share / CRAWLING_SHARE * travel
            tail = head - length
        end

        a[i] = {cx, cy, dx, dy}
        b[i] = {head, tail, amplitude, wave_number}
        c[i] = {2 * math.pi * hash(cycle, i * 3 + 4), snake.bands}
    end

    return a, b, c
end

return rainbows
