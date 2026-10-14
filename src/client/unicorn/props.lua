-- The things around the unicorn in its episodes (client side): the thought bubble with a rainbow, the grass,
-- the flower, the butterfly, the card suit that the horn draws in the air, and the little
-- flying specks (glitter, hearts, grass, stars). They are given as plain tables made by
-- client/unicorn/episodes.lua and painted by client/unicorn/unicorn.lua with the painter functions it hands
-- over. All coordinates are in pixels of the unicorn picture (the unicorn faces left, the ground is at y 44).

local props = {}

-- The bubble: its centre and radii, and the colour of its inside.
local BUBBLE_X, BUBBLE_Y, BUBBLE_RX, BUBBLE_RY = 36, 7, 10, 6.5
local BUBBLE_COLOR = {1.0, 0.98, 1.0}

-- Colours of the things (RGB 0..1).
local RAINBOW = {{1.0, 0.3, 0.45}, {1.0, 0.75, 0.3}, {0.45, 0.85, 0.5}, {0.45, 0.65, 1.0}}
local GREEN = {0.35, 0.78, 0.4}
local GREEN_TIP = {0.6, 0.92, 0.45}
local PETAL = {1.0, 0.97, 0.9}
local CENTRE = {1.0, 0.78, 0.2}
local WING_LIGHT = {1.0, 1.0, 1.0}
local WING_DARK = {0.62, 0.38, 0.95}
local BODY_DARK = {0.3, 0.12, 0.45}
local GLITTER = {{1.0, 0.85, 0.38}, {1.0, 0.45, 0.78}, {1.0, 1.0, 1.0}, {0.7, 0.5, 1.0}}
local HEART = {0.95, 0.2, 0.4}

-- The hourglass in the bubble: the colours of its frame, of its glass (the wall and the empty inside) and of
-- the sand (two, in a chessboard), and the half width of the chamber at every row away from the neck (row 0
-- is the neck itself): rows 1 to 4 are the chamber, and below row 4 are the bars of the frame.
local GLASS_FRAME = {0.55, 0.35, 0.85}
local GLASS_WALL = {0.72, 0.6, 0.95}
local GLASS_INSIDE = {0.9, 0.95, 1.0}
local SAND = {{1.0, 0.85, 0.38}, {1.0, 0.45, 0.78}}
local SPARKLE = {1.0, 1.0, 1.0}
local CHAMBER_HALF_WIDTH = {[0] = 0, 1, 1, 2, 2}
local CHAMBER_ROWS = 4

-- The row of the neck of the hourglass (the middle of the bubble), and the sand cells of a row, middle first.
local NECK_ROW = 7
local CELL_ORDER = {0, -1, 1, -2, 2}

-- The grass: the blades ({x, height}) that grow from the ground (y 43) in front of the unicorn's hooves.
local GRASS_BLADES = {{1, 3}, {3, 2}, {4, 4}, {6, 2}, {8, 3}, {9, 2}, {11, 2}}
local GROUND_ROW = 43

-- The flower: where its stem stands and how tall it grows.
local FLOWER_X = 1
local FLOWER_HEIGHT = 7

-- The card suits that the horn draws: the rows of the picture ("X" is a pixel), the colour, and where the
-- top left corner of the picture is.
local SUIT_X, SUIT_Y = 27, 2
local SUITS = {
    spades = {color = BODY_DARK, rows = {
        "...X...", "..XXX..", ".XXXXX.", "XXXXXXX", "XXXXXXX", ".XX.XX.", "...X...", "..XXX..",
    }},
    hearts = {color = HEART, rows = {
        ".XX.XX.", "XXXXXXX", "XXXXXXX", ".XXXXX.", "..XXX..", "...X...",
    }},
    diamonds = {color = HEART, rows = {
        "...X...", "..XXX..", ".XXXXX.", "XXXXXXX", ".XXXXX.", "..XXX..", "...X...",
    }},
    clubs = {color = BODY_DARK, rows = {
        "..XXX..", "..XXX..", "XX.X.XX", "XXXXXXX", "XX.X.XX", "...X...", "..XXX..",
    }},
}

-- The names of the suits.
props.SUIT_NAMES = {"spades", "hearts", "diamonds", "clubs"}

-- The small hearts of the flying hearts ({x, y} cells) and the cells of a twinkling star.
local HEART_CELLS = {{0, 0}, {2, 0}, {0, 1}, {1, 1}, {2, 1}, {1, 2}}
local STAR_CELLS = {{0, 0}, {1, 0}, {-1, 0}, {0, 1}, {0, -1}}

-- Returns the cells of the suit `name` as a list of {x, y}, in the coordinates of the unicorn picture.
function props.get_suit_cells(name)
    local cells = {}

    for row, line in ipairs(SUITS[name].rows) do
        for column = 1, #line do
            if line:sub(column, column) == "X" then
                table.insert(cells, {x = SUIT_X + column - 1, y = SUIT_Y + row - 1})
            end
        end
    end

    return cells
end

-- Returns the middle of the picture of a suit, as x, y.
function props.get_suit_centre()
    return SUIT_X + 3, SUIT_Y + 3
end

-- Returns true when something in the list covers the place where the little stars twinkle above the
-- unicorn's back (the bubble, the suit).
function props.covers_sky(list)
    for _, item in ipairs(list) do
        if item.kind == "bubble" or item.kind == "suit" then return true end
    end

    return false
end

-- Paints the rainbow in the bubble: four arcs, drawn from the left up to `value` (0..1) of their length.
local function draw_rainbow(item, api)
    local last = math.floor(item.value * 60)

    for band, c in ipairs(RAINBOW) do
        local radius = 8 - band

        for k = 0, last do
            local angle = math.pi - math.pi * k / 60

            api.put(BUBBLE_X + radius * math.cos(angle), 11.5 - radius * math.sin(angle), c[1], c[2], c[3])
        end
    end
end

-- Returns how many cells of sand a row of a chamber holds, `row` rows away from the neck.
local function get_row_cells(row)
    return 2 * CHAMBER_HALF_WIDTH[row] + 1
end

-- Paints the sand of one chamber: `count` cells, filled row by row from the row `from_row` (counted in rows
-- away from the neck) and moving `step` rows on (1 away from the neck, -1 towards it), each row from the
-- middle out. `side` is 1 for the lower chamber and -1 for the upper one. Returns the row nearest to the
-- neck that has sand in it, or nil when there is none.
local function draw_sand(api, cx, time, side, count, from_row, step)
    local row, nearest_row = from_row, nil

    while count > 0 and row >= 1 and row <= CHAMBER_ROWS do
        local cells = math.min(count, get_row_cells(row))
        local y = NECK_ROW + side * row

        for i = 1, cells do
            local x = cx + CELL_ORDER[i]
            local c = SAND[(x + y) % 2 + 1]

            if math.sin(time * 8 + x * 3.1 + y * 1.7) > 0.85 then c = SPARKLE end
            api.put(x, y, c[1], c[2], c[3])
        end

        count = count - cells
        nearest_row = row
        row = row + step
    end

    return nearest_row
end

-- Paints the hourglass of sparkles in the bubble: a frame, a glass, and sand that runs from the upper chamber
-- to the lower one as `item.progress` (0..1) grows (all of it is above at 0 and below at 1); a thin stream
-- falls through the neck meanwhile. `item.time` makes the sand sparkle.
local function draw_hourglass(item, api)
    local capacity = 0
    for row = 1, CHAMBER_ROWS do capacity = capacity + get_row_cells(row) end

    local cx = BUBBLE_X
    local lower = math.floor(item.progress * capacity + 0.5)
    local upper = capacity - lower

    -- the bars of the frame
    for x = -3, 3 do
        api.put(cx + x, NECK_ROW - CHAMBER_ROWS - 1, GLASS_FRAME[1], GLASS_FRAME[2], GLASS_FRAME[3])
        api.put(cx + x, NECK_ROW + CHAMBER_ROWS + 1, GLASS_FRAME[1], GLASS_FRAME[2], GLASS_FRAME[3])
    end

    -- the glass: the neck, then the two chambers, each row with its walls and an empty inside
    for row = 0, CHAMBER_ROWS do
        local half = CHAMBER_HALF_WIDTH[row]

        for _, side in ipairs(row == 0 and {1} or {-1, 1}) do
            local y = NECK_ROW + side * row

            api.put(cx - half - 1, y, GLASS_WALL[1], GLASS_WALL[2], GLASS_WALL[3])
            api.put(cx + half + 1, y, GLASS_WALL[1], GLASS_WALL[2], GLASS_WALL[3])
            for x = -half, half do
                api.put(cx + x, y, GLASS_INSIDE[1], GLASS_INSIDE[2], GLASS_INSIDE[3])
            end
        end
    end

    -- the sand: the lower pile grows from the bottom up, the upper one lies on the neck and thins from the
    -- top; the stream falls from the neck to the pile
    local pile_row = draw_sand(api, cx, item.time, 1, lower, CHAMBER_ROWS, -1)
    draw_sand(api, cx, item.time, -1, upper, 1, 1)

    if upper > 0 and lower < capacity then
        api.put(cx, NECK_ROW, SAND[1][1], SAND[1][2], SAND[1][3])
        for row = 1, (pile_row or CHAMBER_ROWS + 1) - 1 do
            if (math.floor(item.time * 20) + row) % 2 == 0 then
                api.put(cx, NECK_ROW + row, SAND[2][1], SAND[2][2], SAND[2][3])
            end
        end
    end
end

-- Paints the thought bubble of the given size (0..1): two small circles that lead to it, the bubble and,
-- once it has grown, the icon (item.icon: "rainbow" or "hourglass").
local function draw_bubble(item, api)
    local size = item.size
    if size <= 0.05 then return end

    local fill = api.flat(BUBBLE_COLOR)
    api.ellipse(21.5, 9.5, 1.2 * size, 1.2 * size, fill)
    api.ellipse(24, 8.5, 1.8 * size, 1.8 * size, fill)
    api.ellipse(BUBBLE_X, BUBBLE_Y, BUBBLE_RX * size, BUBBLE_RY * size, fill)

    if size < 0.95 then return end
    if item.icon == "rainbow" then
        draw_rainbow(item, api)
    elseif item.icon == "hourglass" then
        draw_hourglass(item, api)
    end
end

-- Paints the grass: the blades of the ground, `item.height` (0..1) of their full height.
local function draw_grass(item, api)
    for _, blade in ipairs(GRASS_BLADES) do
        local height = math.floor(blade[2] * item.height + 0.5)

        for k = 0, height - 1 do
            local c = k == height - 1 and GREEN_TIP or GREEN
            api.put(blade[1], GROUND_ROW - k, c[1], c[2], c[3])
        end
    end
end

-- Paints the flower: the stem grown `item.stem` (0..1) of its height, the petals open `item.bloom` (0..1)
-- and swaying by item.sway pixels.
local function draw_flower(item, api)
    local height = math.floor(FLOWER_HEIGHT * item.stem + 0.5)

    for k = 0, height - 1 do
        api.put(FLOWER_X, GROUND_ROW - k, GREEN[1], GREEN[2], GREEN[3])
    end
    if height >= 4 then
        api.put(FLOWER_X + 1, GROUND_ROW - 2, GREEN_TIP[1], GREEN_TIP[2], GREEN_TIP[3])
        api.put(FLOWER_X + 2, GROUND_ROW - 3, GREEN_TIP[1], GREEN_TIP[2], GREEN_TIP[3])
    end
    if item.bloom <= 0.2 then return end

    local x = FLOWER_X + item.sway
    local y = GROUND_ROW - height

    for _, offset in ipairs({{-1, 0}, {1, 0}, {0, -1}, {0, 1}}) do
        api.put(x + offset[1], y + offset[2], PETAL[1], PETAL[2], PETAL[3])
    end
    if item.bloom > 0.7 then
        for _, offset in ipairs({{-1, -1}, {1, -1}, {-1, 1}, {1, 1}}) do
            api.put(x + offset[1], y + offset[2], PETAL[1], PETAL[2], PETAL[3])
        end
    end
    api.put(x, y, CENTRE[1], CENTRE[2], CENTRE[3])
end

-- Paints the butterfly with its middle at (item.x, item.y); its wings are spread when item.open.
local function draw_butterfly(item, api)
    local x, y = item.x, item.y

    api.put(x, y, BODY_DARK[1], BODY_DARK[2], BODY_DARK[3])
    api.put(x, y + 1, BODY_DARK[1], BODY_DARK[2], BODY_DARK[3])

    for _, side in ipairs({-1, 1}) do
        if item.open then
            for _, cell in ipairs({{1, -1}, {2, -1}, {1, 0}, {2, 0}, {1, 1}}) do
                api.put(x + side * cell[1], y + cell[2], WING_LIGHT[1], WING_LIGHT[2], WING_LIGHT[3])
            end
            for _, cell in ipairs({{3, -1}, {3, 0}, {2, 1}}) do
                api.put(x + side * cell[1], y + cell[2], WING_DARK[1], WING_DARK[2], WING_DARK[3])
            end
        else
            api.put(x + side, y - 1, WING_LIGHT[1], WING_LIGHT[2], WING_LIGHT[3])
            api.put(x + side, y, WING_DARK[1], WING_DARK[2], WING_DARK[3])
        end
    end
end

-- Paints the cells of a card suit that the horn has drawn so far (item.suit, item.cells: {x, y, visible}).
local function draw_suit(item, api)
    local c = SUITS[item.suit].color

    for _, cell in ipairs(item.cells) do
        if cell.visible then api.put(cell.x, cell.y, c[1], c[2], c[3]) end
    end
end

-- The painters of the things, by kind.
local PAINTERS = {
    bubble = draw_bubble, grass = draw_grass, flower = draw_flower, butterfly = draw_butterfly,
    suit = draw_suit,
}

-- Paints the things of the list (see client/unicorn/episodes.lua) with the painter `api`: api.put(x, y, r, g,
-- b), api.ellipse(cx, cy, rx, ry, color) and api.flat(colour).
function props.draw(list, api)
    for _, item in ipairs(list) do
        PAINTERS[item.kind](item, api)
    end
end

-- Plots the flying specks of the list (each {kind, x, y, age, life, color}) with plot(x, y, r, g, b, alpha),
-- which paints a single pixel; they fade out in their last quarter of a second.
function props.draw_particles(particles, plot)
    for _, p in ipairs(particles) do
        local alpha = math.min(1, (p.life - p.age) * 4)

        if p.kind == "glitter" then
            local c = GLITTER[p.color]
            plot(p.x, p.y, c[1], c[2], c[3], alpha)
        elseif p.kind == "heart" then
            for _, cell in ipairs(HEART_CELLS) do
                plot(p.x + cell[1], p.y + cell[2], HEART[1], HEART[2], HEART[3], alpha)
            end
        elseif p.kind == "grass" then
            plot(p.x, p.y, GREEN[1], GREEN[2], GREEN[3], alpha)
        elseif p.kind == "star" then
            for i, cell in ipairs(STAR_CELLS) do
                plot(p.x + cell[1], p.y + cell[2], 1, 0.95, 0.7, i == 1 and alpha or alpha * 0.55)
            end
        end
    end
end

return props
