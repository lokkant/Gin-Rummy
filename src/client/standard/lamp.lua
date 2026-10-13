-- A pixel-art incandescent lamp on the table (client side), in the place of the eye of the horror mode: a
-- glass bulb on a screw base with a filament inside. It burns - the glass is warm and bright, the filament
-- white-hot and a soft glow lights the cloth around it - while it is the player's turn, and is dark
-- otherwise; it lights up and goes out smoothly and shivers a little while it burns. The longer the player
-- takes, the more often it blinks (dips for a moment, sometimes twice in a row). In the opponent's turn it
-- may now and then flash on its own: stutter for a short while, burn steadily for a second and go out,
-- like the eye of the horror mode peeking. The picture is drawn
-- pixel by pixel into a small image every frame (the lamp has no sprite file) and drawn enlarged with the
-- nearest filter, like the card art. Used by client/hud.lua and scenes/layoff_scene.lua.

local love = require "love"

local lamp = {}

-- Size of the picture in its own pixels, the centre of the glass globe and its radius.
local WIDTH = 33
local HEIGHT = 47
local GLOBE_X = 16
local GLOBE_Y = 16
local GLOBE_RADIUS = 12.5

-- The neck joins the globe to the base: it runs from row NECK_TOP, half as wide as NECK_TOP_HALF, to row
-- NECK_BOTTOM, half as wide as NECK_BOTTOM_HALF. Below it come the screw base (rows BASE_TOP..BASE_BOTTOM,
-- half width BASE_HALF) and the small contact at the very bottom.
local NECK_TOP = 24
local NECK_BOTTOM = 31
local NECK_TOP_HALF = 9
local NECK_BOTTOM_HALF = 5.5
local BASE_TOP = 32
local BASE_BOTTOM = 41
local BASE_HALF = 5.5
local CONTACT_BOTTOM = 45
local CONTACT_HALF = 2.5

-- How fast the lamp lights up and goes out (the share of the full light per second).
local LIGHT_UP_SPEED = 4
local GO_OUT_SPEED = 3

-- Blinking while the player takes long: seconds between two blinks when the stress has just started to grow
-- and at full stress (in between they follow the stress; every wait is multiplied by a random number
-- between BLINK_RANDOM_LOW and _HIGH), how long a blink lasts (a random time between the two) and how much
-- light is left in it (a share of the full light, a random number between the two). From this stress on
-- a blink is sometimes doubled (the chance grows to DOUBLE_BLINK_CHANCE at full stress).
local BLINK_CALM_INTERVAL = 4.0
local BLINK_PANIC_INTERVAL = 0.3
local BLINK_RANDOM_LOW = 0.6
local BLINK_RANDOM_HIGH = 1.4
local BLINK_MIN_TIME = 0.05
local BLINK_MAX_TIME = 0.12
local BLINK_MIN_LIGHT = 0.05
local BLINK_MAX_LIGHT = 0.3
local DOUBLE_BLINK_CHANCE = 0.6
local DOUBLE_BLINK_GAP = 0.09

-- The flash in the opponent's turn: seconds the opponent's turn has to last (a random time between the two,
-- counted in the opponent's turns only) until it comes, how long the lamp stutters first and how long it
-- burns steadily after that. The stutter changes between on and off every STUTTER_MIN_TIME..
-- STUTTER_MAX_TIME seconds.
local FLASH_MIN_WAIT = 20
local FLASH_MAX_WAIT = 45
local FLASH_STUTTER_TIME = 0.6
local FLASH_LIT_TIME = 1.0
local STUTTER_MIN_TIME = 0.04
local STUTTER_MAX_TIME = 0.12

-- How many times bigger a pixel of the lamp is than a pixel of the eye of the horror mode (the lamp is a
-- tall, narrow picture and should stand out as much as the eye).
local SIZE_FACTOR = 1.9

-- Size of the glow in globe radii and its largest opacity.
local GLOW_RADIUS = 3.4
local GLOW_ALPHA = 0.55

-- Colours (RGB 0..1): the outline of the glass, the metal of the base (light and dark thread), the contact,
-- the support wires and the filament cold and white-hot.
local OUTLINE_OFF = {0.62, 0.66, 0.7}
local OUTLINE_ON = {1.0, 0.9, 0.62}
local METAL_LIGHT = {0.68, 0.66, 0.62}
local METAL_DARK = {0.4, 0.38, 0.36}
local CONTACT = {0.28, 0.25, 0.22}
local WIRE_OFF = {0.4, 0.38, 0.36}
local WIRE_ON = {0.95, 0.82, 0.55}
local FILAMENT_OFF = {0.36, 0.32, 0.3}
local FILAMENT_ON = {1.0, 0.97, 0.78}

-- The shared picture buffers and the glow image (made once).
local image_data
local image
local glow

-- Returns the colour between a and b, `amount` of the way (0 = a, 1 = b), as r, g, b.
local function mix(a, b, amount)
    return a[1] + (b[1] - a[1]) * amount, a[2] + (b[2] - a[2]) * amount, a[3] + (b[3] - a[3]) * amount
end

-- Makes the picture buffers and the round glow image (once). The glow is a soft white disc that fades to
-- nothing at its edge, tinted when it is drawn.
local function prepare()
    if image_data ~= nil then return end

    image_data = love.image.newImageData(WIDTH, HEIGHT)
    image = love.graphics.newImage(image_data)
    image:setFilter("nearest", "nearest")

    local size = 64
    local glow_data = love.image.newImageData(size, size)
    for y = 0, size - 1 do
        for x = 0, size - 1 do
            local distance = math.sqrt((x + 0.5 - size / 2) ^ 2 + (y + 0.5 - size / 2) ^ 2) / (size / 2)
            local alpha = math.max(0, 1 - distance) ^ 2
            glow_data:setPixel(x, y, 1, 1, 1, alpha)
        end
    end
    glow = love.graphics.newImage(glow_data)
    glow:setFilter("linear", "linear")
end

-- True when the pixel (x, y) is glass: the globe or its neck.
local function is_glass(x, y)
    local dx, dy = x - GLOBE_X, y - GLOBE_Y

    if dx * dx + dy * dy <= GLOBE_RADIUS * GLOBE_RADIUS then return true end

    if y >= NECK_TOP and y <= NECK_BOTTOM then
        local t = (y - NECK_TOP) / (NECK_BOTTOM - NECK_TOP)
        return math.abs(dx) <= NECK_TOP_HALF + (NECK_BOTTOM_HALF - NECK_TOP_HALF) * t
    end

    return false
end

-- Returns the colour of the metal part at the pixel, as r, g, b, a, or nil when there is none: the screw base
-- with its dark and light threads and darker edges, and the contact under it.
local function get_metal_color(x, y)
    local dx = math.abs(x - GLOBE_X)

    if y >= BASE_TOP and y <= BASE_BOTTOM and dx <= BASE_HALF then
        local is_dark_thread = (y - BASE_TOP) % 3 == 0
        local color = (is_dark_thread or dx >= BASE_HALF - 0.5) and METAL_DARK or METAL_LIGHT
        return color[1], color[2], color[3], 1
    elseif y > BASE_BOTTOM and y <= CONTACT_BOTTOM and dx <= CONTACT_HALF then
        return CONTACT[1], CONTACT[2], CONTACT[3], 1
    end

    return nil
end

-- Paints the whole picture for a lamp that burns with `light` (0..1) into the image data: the glass (cold and
-- clear when dark, warm and bright when lit, with an outline and a reflection), the filament on its two
-- support wires and the metal base.
local function render(light)
    for y = 0, HEIGHT - 1 do
        for x = 0, WIDTH - 1 do
            local r, g, b, a = 0, 0, 0, 0
            local metal_r, metal_g, metal_b, metal_a = get_metal_color(x, y)

            if metal_r ~= nil then
                r, g, b, a = metal_r, metal_g, metal_b, metal_a
            elseif is_glass(x, y) then
                local is_edge = not (is_glass(x - 1, y) and is_glass(x + 1, y) and is_glass(x, y - 1) and
                                     is_glass(x, y + 1))

                if is_edge then
                    r, g, b = mix(OUTLINE_OFF, OUTLINE_ON, light)
                    a = 0.95
                else
                    -- hotter near the filament, a deeper orange towards the glass
                    local heat = math.min(1, math.sqrt((x - GLOBE_X) ^ 2 + (y - GLOBE_Y + 2) ^ 2) / GLOBE_RADIUS)
                    local warm_r, warm_g, warm_b = mix({1, 0.97, 0.78}, {1, 0.7, 0.26}, heat)
                    local cold_r, cold_g, cold_b = 0.78, 0.86, 0.92

                    r = cold_r + (warm_r - cold_r) * light
                    g = cold_g + (warm_g - cold_g) * light
                    b = cold_b + (warm_b - cold_b) * light
                    a = 0.18 + 0.5 * light
                end

                -- the reflection of a window on the upper left of the globe
                if (x - (GLOBE_X - 6)) ^ 2 + (y - (GLOBE_Y - 6)) ^ 2 <= 2.2 then
                    r, g, b, a = 1, 1, 1, 0.75
                end
            end

            -- the two support wires and the coil between them (drawn over the glass)
            local is_wire = (x == GLOBE_X - 3 or x == GLOBE_X + 3) and y >= 13 and y <= NECK_BOTTOM
            local is_coil = x >= GLOBE_X - 3 and x <= GLOBE_X + 3 and y == 12 + x % 2
            if is_coil then
                r, g, b = mix(FILAMENT_OFF, FILAMENT_ON, light)
                a = 1
            elseif is_wire then
                r, g, b = mix(WIRE_OFF, WIRE_ON, light)
                a = 1
            end

            image_data:setPixel(x, y, r, g, b, a)
        end
    end

    image:replacePixels(image_data)
end

-- Creates the state of one lamp: dark at first. `light` is how much it burns now (0..1), `time` runs on for
-- the shiver. The rest is the timing of the blinks and of the flash: seconds to the next blink (nil = not
-- drawn yet), the blink that is on now (`blink_left` seconds of it, `blinks_to_come` more after it, after a
-- gap of `blink_gap_left`), seconds to the next flash (nil = not drawn yet), seconds of the flash that is on
-- (`flash_left`) and the stutter (`stutter_left` seconds until it changes, `is_stutter_on`).
function lamp.create()
    return {
        light = 0, time = 0,
        blink_wait = nil, blink_left = 0, blinks_to_come = 0, blink_gap_left = 0, blink_light = 1,
        flash_wait = nil, flash_left = 0, stutter_left = 0, is_stutter_on = true
    }
end

-- Returns a random number between low and high.
local function between(low, high)
    return low + love.math.random() * (high - low)
end

-- Starts a blink: the light dips to a random small share of the full light for a random short time.
local function start_blink(self)
    self.blink_left = between(BLINK_MIN_TIME, BLINK_MAX_TIME)
    self.blink_light = between(BLINK_MIN_LIGHT, BLINK_MAX_LIGHT)
end

-- Runs the blinks of a lamp that burns while the player hesitates (`stress` 0..1): the waits get shorter
-- with the stress, a blink may be doubled, and with no stress there are none.
local function update_blinks(self, dt, is_burning, stress)
    if self.blink_left > 0 then
        self.blink_left = self.blink_left - dt
        if self.blink_left <= 0 and self.blinks_to_come > 0 then
            self.blinks_to_come = self.blinks_to_come - 1
            self.blink_gap_left = DOUBLE_BLINK_GAP
        end
    elseif self.blink_gap_left > 0 then
        self.blink_gap_left = self.blink_gap_left - dt
        if self.blink_gap_left <= 0 then start_blink(self) end
    end

    if not is_burning or stress <= 0 then
        self.blink_wait = nil
        return
    end

    if self.blink_wait == nil then
        local interval = BLINK_CALM_INTERVAL + (BLINK_PANIC_INTERVAL - BLINK_CALM_INTERVAL) * stress
        self.blink_wait = interval * between(BLINK_RANDOM_LOW, BLINK_RANDOM_HIGH)
    end

    self.blink_wait = self.blink_wait - dt
    if self.blink_wait <= 0 then
        self.blink_wait = nil
        start_blink(self)
        self.blinks_to_come = love.math.random() < DOUBLE_BLINK_CHANCE * stress and 1 or 0
    end
end

-- Runs the flash of the lamp in the opponent's turn (`is_waiting`): after a random time it stutters on and
-- off for FLASH_STUTTER_TIME, then burns steadily for FLASH_LIT_TIME. Returns true while the flash wants the
-- lamp lit.
local function update_flash(self, dt, is_waiting)
    if self.flash_left <= 0 and is_waiting then
        if self.flash_wait == nil then self.flash_wait = between(FLASH_MIN_WAIT, FLASH_MAX_WAIT) end

        self.flash_wait = self.flash_wait - dt
        if self.flash_wait <= 0 then
            self.flash_wait = nil
            self.flash_left = FLASH_STUTTER_TIME + FLASH_LIT_TIME
            self.stutter_left = 0
            -- it comes on at once, then stutters
            self.light = 1
        end
    elseif self.flash_left > 0 then
        self.flash_left = self.flash_left - dt

        if self.flash_left > FLASH_LIT_TIME then
            self.stutter_left = self.stutter_left - dt
            if self.stutter_left <= 0 then
                self.is_stutter_on = not self.is_stutter_on
                self.stutter_left = between(STUTTER_MIN_TIME, STUTTER_MAX_TIME)
            end
        else
            self.is_stutter_on = true
        end
    end

    return self.flash_left > 0
end

-- Moves the lamp on for a frame of dt seconds: it burns while `is_lit` (the player's turn) or while a flash
-- lasts, and goes out otherwise, smoothly. `stress` (0..1) is how long the player has taken: the more, the
-- more often it blinks. `is_waiting` is true in the opponent's turn, when it may flash.
function lamp.update(self, dt, is_lit, stress, is_waiting)
    self.time = self.time + dt

    local is_flashing = update_flash(self, dt, is_waiting)
    local is_burning = is_lit or is_flashing

    if is_burning then
        self.light = math.min(1, self.light + LIGHT_UP_SPEED * dt)
    else
        self.light = math.max(0, self.light - GO_OUT_SPEED * dt)
    end

    update_blinks(self, dt, is_lit and self.light > 0.9, stress or 0)
end

-- Returns how much the lamp shines now (0..1): its light, dipped by a blink and by the stutter of a flash,
-- and shivering a little while it burns fully.
function lamp.get_shown_light(self)
    local shown = self.light

    if self.blink_left > 0 then shown = shown * self.blink_light end
    if self.flash_left > FLASH_LIT_TIME and not self.is_stutter_on then shown = shown * 0.08 end

    if shown > 0.9 then
        shown = shown * (1 - 0.03 * (0.5 + 0.5 * math.sin(self.time * 31)))
    end

    return shown
end

-- Size of one pixel of the lamp picture on the screen: a whole number, so the enlarged pixels stay square and
-- equally sized; it follows the window size like the cards do, SIZE_FACTOR times bigger than the pixels of
-- the eye.
function lamp.get_pixel_size()
    return math.max(1, math.floor(scale * SIZE_FACTOR + 0.5))
end

-- Draws the lamp centred at (screen_x, screen_y); every lamp pixel is pixel_size screen pixels wide. The glow
-- is added to the cloth first, then the lamp itself, both as bright as lamp.get_shown_light says.
function lamp.draw(self, screen_x, screen_y, pixel_size)
    prepare()

    local shown = lamp.get_shown_light(self)
    local left = screen_x - WIDTH * pixel_size / 2
    local top = screen_y - HEIGHT * pixel_size / 2

    if shown > 0.01 then
        local center_x = left + (GLOBE_X + 0.5) * pixel_size
        local center_y = top + (GLOBE_Y + 0.5) * pixel_size
        local size = 2 * GLOW_RADIUS * GLOBE_RADIUS * pixel_size / glow:getWidth()

        love.graphics.setBlendMode("add")
        love.graphics.setColor(1, 0.76, 0.38, GLOW_ALPHA * shown)
        love.graphics.draw(glow, center_x, center_y, 0, size, size, glow:getWidth() / 2, glow:getHeight() / 2)
        love.graphics.setBlendMode("alpha")
    end

    render(shown)

    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(image, left, top, 0, pixel_size, pixel_size)
end

return lamp
