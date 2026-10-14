-- The mouse cursor of the unicorn atmosphere (client side): a small pixel-art unicorn horn instead of the
-- arrow, a cone with gold and white spiral stripes and a violet ring at its base, tilted like the arrow. Its
-- tip is the point that clicks. It is drawn pixel by pixel into a tiny image and enlarged with the nearest
-- filter, like the card art. client/cursor.lua decides when it is shown (and hides the system cursor) and
-- draws it last, over everything.

local love = require "love"
local layout = require "client/layout"

local horn = {}

-- Size of the picture in its own pixels and the point of the tip (the point that clicks).
local WIDTH = 15
local HEIGHT = 21
local TIP_X = 2
local TIP_Y = 2

-- The length of the horn, the half width at its base (pixels) and its tilt away from the vertical (radians;
-- the base lies down and to the right of the tip, like the tail of an arrow cursor).
local LENGTH = 16
local BASE_HALF_WIDTH = 4.2
local TILT = math.rad(24)

-- How many screen pixels one pixel of the picture takes in a window of the reference size (see
-- layout.get_size_factor); the real number is rounded to a whole one so the pixels stay square and sharp.
local PIXEL_SIZE = 2

-- Colours of the picture, RGBA.
local OUTLINE = {0.4, 0.18, 0.55, 1}
local GOLD = {1.0, 0.85, 0.38, 1}
local WHITE = {1.0, 0.97, 0.9, 1}
local RING = {0.66, 0.36, 0.9, 1}
local TRANSPARENT = {0, 0, 0, 0}

-- The image data and the image that shows it (made once).
local data
local image

-- Returns the colour of the horn at the pixel (x, y), or nil when the pixel is outside the horn: along the
-- axis u (from the tip, 0..LENGTH) and across it v, the horn is a cone; stripes run round it diagonally and
-- its last two pixels are the violet ring.
local function get_horn_color(x, y)
    local dx, dy = x - TIP_X, y - TIP_Y
    local u = dx * math.sin(TILT) + dy * math.cos(TILT)
    local v = dx * math.cos(TILT) - dy * math.sin(TILT)

    if u < 0 or u > LENGTH or math.abs(v) > u * BASE_HALF_WIDTH / LENGTH + 0.4 then return nil end
    if u > LENGTH - 2.2 then return RING end

    local stripe = math.floor((u + v * 0.9) / 2)
    return stripe % 2 == 0 and GOLD or WHITE
end

-- Paints the picture: the horn, with an outline round it.
local function paint()
    for y = 0, HEIGHT - 1 do
        for x = 0, WIDTH - 1 do
            local color = get_horn_color(x, y)

            local touches_horn = get_horn_color(x - 1, y) or get_horn_color(x + 1, y) or
                                 get_horn_color(x, y - 1) or get_horn_color(x, y + 1)

            if color == nil and touches_horn then
                color = OUTLINE
            end

            color = color or TRANSPARENT
            data:setPixel(x, y, color[1], color[2], color[3], color[4])
        end
    end
end

-- Draws the horn with its tip at the mouse position (the point that clicks). Leaves the colour white and the
-- shader off.
function horn.draw()
    if image == nil then
        data = love.image.newImageData(WIDTH, HEIGHT)
        paint()
        image = love.graphics.newImage(data)
        image:setFilter("nearest", "nearest")
    end

    local size = math.max(1, math.floor(PIXEL_SIZE * layout.get_size_factor() + 0.5))
    local x, y = love.mouse.getPosition()

    love.graphics.setShader()
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(image, math.floor(x) - (TIP_X + 0.5) * size, math.floor(y) - (TIP_Y + 0.5) * size, 0,
                       size, size)
end

return horn
