-- All GLSL shaders, compiled once when this module is required (client only: needs love.graphics).
-- They are globals: dragging_card_shader, hovered_card_shader, card_shader, highlight_card_shader,
-- highlight_hovered_card_shader and spotlight_shader.
-- Card shaders use `uv`, the texture coordinate in 0..1 over the whole card image, so their effects scale
-- with the card. `time` is love.timer.getTime(), sent by the caller every frame before drawing.

local love = require "love"

-- Outline colours (RGB) of the 1st, 2nd and 3rd meld of a hand: blue, green, red. Three are enough because
-- 11 cards hold at most three melds. Used with highlight_card_shader for the player's and the revealed
-- opponent's hand.
combination_colors = {{0.0, 0.0, 1.0}, {0.0, 1.0, 0.0}, {1.0, 0.0, 0.0}}

-- Shine sweep for the card being dragged: a soft white diagonal band crosses the card every 2 seconds.
dragging_card_shader = love.graphics.newShader([[
// time: seconds, set from Lua every frame.
extern number time;

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen_coords)
{
    vec4 pixel = Texel(tex, uv);

    // A 2 s cycle: the band travels for the first 1.8 s, the rest is a pause.
    float cycle = mod(time, 2.0);

    // shineTime fades the band in during the first 0.35 s and out between 1.4 s and 1.8 s.
    float fadeIn  = smoothstep(0.0, 0.35, cycle);
    float fadeOut = 1.0 - smoothstep(1.4, 1.8, cycle);
    float shineTime = fadeIn * fadeOut;

    // Centre of the band along the diagonal axis: from just left of the card (-0.25) to just right (1.25).
    float center = mix(-0.25, 1.25, cycle / 1.8);
    // Diagonal coordinate; the 0.35 share of y tilts the band slightly.
    float diagonal = uv.x + uv.y * 0.35;

    // Distance of this pixel from the band's centre line; shine is 1 on the line and 0 beyond 0.16.
    float distance = abs(diagonal - center);
    float shine = 1.0 - smoothstep(0.0, 0.16, distance);

    // Fade the band in and out over the cycle.
    shine *= shineTime;

    vec3 shineColor = vec3(1., 1., 1.);

    // Blend towards white by up to 65 %.
    pixel.rgb = mix(
        pixel.rgb,
        shineColor,
        shine * 0.65
    );

    // Darken the outer rim of the band by at most 4 %, so the band looks glossy instead of flat.
    float edge = smoothstep(0.0, 0.25, distance);
    pixel.rgb -= shine * edge * 0.04;

    // Multiplying by `color` keeps the tint and alpha set with love.graphics.setColor.
    return pixel * color;
}
]])

-- Dragging and hovering use the same shine.
hovered_card_shader = dragging_card_shader

-- Subtle shimmer of ordinary cards: every cell of the texture gets its own pseudo-random phase, so the
-- brightness of the surface flickers by +-0.025 and the card looks slightly alive.
card_shader = love.graphics.newShader([[
extern number time;

vec4 effect(vec4 color, Image texture, vec2 uv, vec2 screen_coords)
{
    // Two noise grids over the card: 180 x 180 and 360 x 360 cells (different hash constants).
    vec2 p = uv * 180.0;

    // Classic one-line hash: a pseudo-random number in 0..1 for each cell (the constants are the usual
    // magic numbers of this hash, only their irregularity matters).
    float n = fract(
        sin(dot(floor(p), vec2(127.1, 311.7)))
        * 43758.5453123
    );

    vec2 p2 = uv * 360.0;
    float n2 = fract(
        sin(dot(floor(p2), vec2(269.5, 183.3)))
        * 43758.5453123
    );

    // The coarse and the fine layer are mixed 65 / 35.
    float noise = mix(n, n2, 0.35);

    // Every cell oscillates with its own phase (noise * 2*pi = 6.28318); animation is in 0..1.
    float animation = sin(time * 1.5 + noise * 6.28318) * 0.5 + 0.5;

    // Brightness offset of -0.025..+0.025, added to every colour channel.
    float amount = mix(-0.025, 0.025, animation);

    // Alpha is kept, so the rounded corners stay transparent.
    vec4 tex = Texel(texture, uv);

    return vec4(
        tex.rgb + amount,
        tex.a
    );
}
]])

-- Pulsing outline in `highlight_color` for cards that belong to a meld (one colour per meld).
highlight_card_shader = love.graphics.newShader([[
extern number time;
extern vec3 highlight_color;

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screenPos)
{
    vec4 base = Texel(tex, uv) * color;

    // edge: distance of this pixel to the nearest card border in uv units (0 on the border itself).
    float edge = min(
        min(uv.x, 1.0 - uv.x),
        min(uv.y, 1.0 - uv.y)
    );

    // edgeGlow: 1 on the border, falling to 0 within 3 % of the card size.
    float edgeGlow = 1.0 - smoothstep(0.0, 0.03, edge);

    // Pulse between 0.7 and 1.0, repeating about every 2 s.
    float pulse = 0.85 + 0.15 * sin(time * 3.0);

    // Mix the outline colour into the border pixels, at most 80 %, so the card art stays readable.
    vec3 tinted = mix(
        base.rgb,
        highlight_color,
        edgeGlow * 0.8 * pulse
    );

    // The original alpha is kept.
    return vec4(tinted, base.a);
}
]])

-- Outline of highlight_card_shader plus the shine of dragging_card_shader, for a hovered or dragged card
-- that is part of a meld.
highlight_hovered_card_shader = love.graphics.newShader([[
extern number time;
extern vec3 highlight_color;

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen_coords)
{
    vec4 pixel = Texel(tex, uv);

    // combination outline (same as highlight_card_shader)
    float edge = min(
        min(uv.x, 1.0 - uv.x),
        min(uv.y, 1.0 - uv.y)
    );

    float edgeGlow = 1.0 - smoothstep(0.0, 0.03, edge);
    float pulse = 0.85 + 0.15 * sin(time * 3.0);

    pixel.rgb = mix(
        pixel.rgb,
        highlight_color,
        edgeGlow * 0.8 * pulse
    );

    // shine (same as dragging_card_shader)
    float cycle = mod(time, 2.0);

    float fadeIn  = smoothstep(0.0, 0.35, cycle);
    float fadeOut = 1.0 - smoothstep(1.4, 1.8, cycle);
    float shineTime = fadeIn * fadeOut;

    float center = mix(-0.25, 1.25, cycle / 1.8);
    float diagonal = uv.x + uv.y * 0.35;

    float distance = abs(diagonal - center);
    float shine = 1.0 - smoothstep(0.0, 0.16, distance);

    shine *= shineTime;

    pixel.rgb = mix(
        pixel.rgb,
        vec3(1., 1., 1.),
        shine * 0.65
    );

    float shineEdge = smoothstep(0.0, 0.25, distance);
    pixel.rgb -= shine * shineEdge * 0.04;

    return pixel * color;
}
]])

-- The table felt with its vignette (see client/felt.lua). It is drawn onto a stretched 1x1 white image that
-- covers the window, so the picture carries no information and everything comes from the texture
-- coordinates. The lit parts are bright and warm, the rest is darker and covered with a fine checker
-- pattern, so the difference does not rely on colour alone.
spotlight_shader = love.graphics.newShader([[
// time: seconds, set from Lua every frame (the light breathes a little).
extern number time;
// felt_color: the plain table colour, RGB 0..1.
extern vec3 felt_color;
// unlit_brightness: brightness of the part without light (1 = same as the lit part, 0 = black).
extern number unlit_brightness;
// lights: up to four elliptical lights {centre x, centre y, level}; x and y are in texture coordinates
// (0 = left / top edge, 1 = right / bottom edge) and level is 0 (off) to 1 (full). Lua moves and fades them.
extern vec3 lights[4];
// spread: scales the size of every light (1 = the normal size, less = smaller lights and a darker rim).
extern number spread;
// snake_a: up to eight rainbow snakes crawl over the cloth, {x, y of a point of the line a snake crawls along
// (screen pixels), the direction of the line (a unit vector, 45 degrees)}; Lua moves them.
extern vec4 snake_a[8];
// snake_b: {head, tail (distances along the line from that point; the snake lies between them, a snake that is
// not there has its tail after its head), amplitude (pixels) and wave number (radians per pixel) of the sine
// wave the snake winds in}.
extern vec4 snake_b[8];
// snake_c: {phase of the wave (radians), width of one of the four bands (in rainbow pixels)}.
extern vec2 snake_c[8];
// snake_count: how many of the snakes are shown (the first ones).
extern number snake_count;
// rainbow_pixel: the size of one rainbow pixel in screen pixels; rainbow_strength: how much of the rainbow
// shows in the cloth (0 = none, the table is plain).
extern number rainbow_pixel;
extern number rainbow_strength;
// plain: 1 paints only the cloth with the rainbows (the menus), 0 the table with its light.
extern number plain;

// Returns the colour of the band of a rainbow (0 = the outer one) in RGB.
vec3 rainbow_band_color(float band)
{
    if (band < 1.0) return vec3(1.0, 0.3, 0.45);
    if (band < 2.0) return vec3(1.0, 0.75, 0.3);
    if (band < 3.0) return vec3(0.45, 0.85, 0.5);
    return vec3(0.45, 0.65, 1.0);
}

// Returns the cloth colour at a point of the screen with the rainbow snakes on it: the point is moved to the
// middle of its rainbow pixel, then for every snake the distance along its line and the distance from the
// winding middle line of the snake (measured across it) tell whether the point is in the snake and in which
// of the four bands. The snake narrows to a round end at its head and its tail.
vec3 cloth_at(vec2 screen_pos)
{
    vec2 cell_pos = (floor(screen_pos / rainbow_pixel) + 0.5) * rainbow_pixel;
    vec3 cloth = felt_color;

    for (int i = 0; i < 8; i++)
    {
        if (float(i) >= snake_count) break;

        vec2 relative = cell_pos - snake_a[i].xy;
        vec2 direction = snake_a[i].zw;
        float along = dot(relative, direction);
        if (along >= snake_b[i].y && along <= snake_b[i].x)
        {
            float across = dot(relative, vec2(-direction.y, direction.x));
            float wave = snake_b[i].w * along + snake_c[i].x;
            float slope = snake_b[i].z * snake_b[i].w * cos(wave);
            float from_middle = (across - snake_b[i].z * sin(wave)) / sqrt(1.0 + slope * slope);

            float half_width = 2.0 * snake_c[i].y * rainbow_pixel;
            float to_end = clamp(min(along - snake_b[i].y, snake_b[i].x - along) / half_width, 0.0, 1.0);
            float width_here = half_width * sqrt(1.0 - (1.0 - to_end) * (1.0 - to_end));

            if (abs(from_middle) < width_here)
            {
                float band = floor((from_middle + width_here) / (2.0 * width_here) * 4.0);
                cloth = mix(felt_color, rainbow_band_color(band), rainbow_strength);
            }
        }
    }

    return cloth;
}

vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords)
{
    // The plain cloth of the menus has no light at all.
    if (plain > 0.5)
    {
        return vec4(cloth_at(screen_coords), 1.0) * color;
    }

    // Each light is an ellipse, wide horizontally and tall enough to reach past the middle of the table,
    // so the stock and the discard pile stay readable for both players. d is 1 at the edge of the ellipse.
    float lit = 0.0;
    for (int i = 0; i < 4; i++)
    {
        vec2 p = (texture_coords - lights[i].xy) / (vec2(0.85, 0.62) * spread);
        float d = length(p);
        lit = max(lit, (1.0 - smoothstep(0.15, 1.0, d)) * lights[i].z);
    }

    // A slow +-4 % breathing of the light.
    lit *= 0.96 + 0.04 * sin(time * 1.5);

    // The rainbows are painted into the cloth before the light, so the vignette darkens them too.
    vec3 cloth = cloth_at(screen_coords);

    // Brightness from unlit_brightness to 1.1 (lit) and a little warm yellow in the lit area.
    float brightness = mix(unlit_brightness, 1.1, lit);
    vec3 col = cloth * brightness + vec3(0.07, 0.05, 0.0) * lit;

    // Checker of 3x3 pixels that darkens the unlit area a bit more (dither).
    float checker = mod(floor(screen_coords.x / 3.0) + floor(screen_coords.y / 3.0), 2.0);
    col *= 1.0 - 0.07 * (1.0 - lit) * checker;

    return vec4(col, 1.0) * color;
}
]])
