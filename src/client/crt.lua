-- The old-television look of the whole screen (client side). main.lua draws the scene and the wipe into an
-- off-screen canvas (begin_frame) and then paints that canvas to the window through a shader (end_frame):
-- the picture is bent a little (the middle is magnified by CURVATURE, the corners are cut round), has faint
-- scanlines, a slight colour fringe towards the edges, a darker rim, grain and a slow bright band rolling
-- down. The brightness does not flicker. Everything is kept weak so that the table stays as it is. The
-- mouse is mapped through the same bend (to_scene, install), so a click lands on what is shown.
-- `crt.enabled = false` (the --no-crt flag) draws the scene straight to the window.

local love = require "love"

local crt = {}

-- Set to false to switch the effect off.
crt.enabled = true

-- How much the picture is bent: the middle is magnified by this share, the edge centres stay where they are
-- and the corners are pushed out by it (0 = flat). 0.02 moves a point halfway to the edge by about 1 %
-- of the window width.
local CURVATURE = 0.02

-- The canvas the scene is drawn into and the shader that shows it; made when first needed (and the canvas
-- again when the window changes size).
local canvas
local shader

-- Strength of each part of the effect, in the shader (fractions of the brightness unless noted): scanlines,
-- grain, the rolling band, the darkening of the corners, and the colour fringe at the edge in shares of the
-- width.
local SCANLINE_STRENGTH = 0.3
local GRAIN_STRENGTH = 0.08
local BAND_STRENGTH = 0.04
local CORNER_DARKENING = 0.16
local FRINGE = 0.0012

-- The shader: bends the picture, then adds the effects. `time` is love.timer.getTime(), `resolution` the
-- size of the canvas in pixels. The constants are written into the code with string.format.
local SHADER_CODE = [[
extern number time;
extern vec2 resolution;

// Where the picture shown at the screen position uv comes from: the same bend as crt.to_scene.
vec2 bend(vec2 uv)
{
    vec2 c = uv * 2.0 - 1.0;
    c *= 1.0 + %f * (dot(c, c) - 1.0);
    return c * 0.5 + 0.5;
}

// A pseudo-random number in 0..1 for a point.
float hash(vec2 p)
{
    return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen_coords)
{
    vec2 p = bend(uv);

    // Outside of the bent picture (the cut corners) the screen is black, with a soft edge.
    float inside = smoothstep(0.0, 0.003, min(min(p.x, 1.0 - p.x), min(p.y, 1.0 - p.y)));
    if (inside <= 0.0) {
        return vec4(0.0, 0.0, 0.0, 1.0);
    }

    // Colour fringe: red and blue are shifted apart a little, more towards the edges.
    vec2 fringe = (p - 0.5) * %f;
    vec3 rgb = vec3(Texel(tex, p + fringe).r, Texel(tex, p).g, Texel(tex, p - fringe).b);

    // Scanlines: a fine pattern of three-pixel period, with the average brightness kept.
    float line = 0.5 + 0.5 * sin(p.y * resolution.y * 6.2831853 / 3.0);
    rgb *= (1.0 - %f * line) * (1.0 + %f * 0.5);

    // A faint band that rolls down the screen every 14 seconds.
    float rolled = fract(p.y - time / 14.0);
    float band = smoothstep(0.0, 0.08, rolled) * (1.0 - smoothstep(0.08, 0.16, rolled));
    rgb *= 1.0 + %f * band;

    // Grain, new every frame.
    rgb += (hash(screen_coords + fract(time) * 100.0) - 0.5) * %f;

    // The rim is darker.
    vec2 c = p * 2.0 - 1.0;
    rgb *= 1.0 - %f * pow(dot(c, c) * 0.5, 2.0);

    return vec4(rgb * inside, 1.0) * color;
}
]]

-- Returns the shader (made once).
local function get_shader()
    if shader == nil then
        shader = love.graphics.newShader(string.format(SHADER_CODE, CURVATURE, FRINGE, SCANLINE_STRENGTH,
            SCANLINE_STRENGTH, BAND_STRENGTH, GRAIN_STRENGTH, CORNER_DARKENING))
    end

    return shader
end

-- Returns where, in the scene, the point shown at the window position (x, y) comes from: what the mouse
-- sees under the cursor. The same bend as in the shader. Unchanged when the effect is off.
function crt.to_scene(x, y)
    if not crt.enabled then return x, y end

    local w, h = love.graphics.getDimensions()
    local cx, cy = x / w * 2 - 1, y / h * 2 - 1
    local factor = 1 + CURVATURE * (cx * cx + cy * cy - 1)

    return (cx * factor * 0.5 + 0.5) * w, (cy * factor * 0.5 + 0.5) * h
end

-- Makes love.mouse.getPosition answer in scene coordinates (see to_scene), so hovering follows the picture
-- the player sees. Called once at startup.
function crt.install()
    local get_position = love.mouse.getPosition

    love.mouse.getPosition = function()
        return crt.to_scene(get_position())
    end
end

-- Starts a frame: from now on drawing goes to the off-screen canvas (made again when the window size
-- changed). Does nothing while the effect is off.
function crt.begin_frame()
    if not crt.enabled then return end

    local w, h = love.graphics.getDimensions()

    if canvas == nil or canvas:getWidth() ~= w or canvas:getHeight() ~= h then
        canvas = love.graphics.newCanvas(w, h)
    end

    love.graphics.setCanvas(canvas)
    love.graphics.clear(0, 0, 0, 1)
end

-- Ends the frame: shows the canvas on the window through the shader (or on the canvas `target`, which
-- tests use to look at the result). Does nothing while the effect is off.
function crt.end_frame(target)
    if not crt.enabled then return end

    love.graphics.setCanvas(target)
    love.graphics.origin()

    local crt_shader = get_shader()
    crt_shader:send("time", love.timer.getTime())
    crt_shader:send("resolution", {canvas:getPixelWidth(), canvas:getPixelHeight()})

    love.graphics.setShader(crt_shader)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(canvas, 0, 0)
    love.graphics.setShader()
    love.graphics.setCanvas()
end

return crt
