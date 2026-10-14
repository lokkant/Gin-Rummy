-- Mouse handling of the game scene while playing: taking cards from the stock or the discard pile, picking a
-- card with a click (state.selected_card: it stays lifted until it is clicked again or another card is
-- picked), discarding by dropping a card onto the discard pile or by clicking the pile while a card is
-- picked, cycling meld arrangements (the button under KNOCK and the right mouse button) and pressing KNOCK
-- (it throws the picked card away). The keyboard does the same: 1-9 and 0 pick the first ten cards of the
-- hand, - the eleventh, Space throws the picked card away and Enter knocks with it. Any change of the hand
-- puts the pick back. Moves are applied optimistically: the client updates its own view and tells the
-- server at the same time (only a stock draw waits for the server's card). Overlays get the clicks first
-- (game_client.lua).

local network = require "network"
local ui = require "ui"
local layout = require "client/layout"
local knock = require "client/knock"
local sounds = require "client/sounds"

local input = {}

-- A press on a card that ends less than this many pixels from where it began is a click (it picks the
-- card); a longer move is a drag.
local CLICK_DISTANCE = 6

-- The hand position (1 = leftmost card) that each key picks: 1-9 and 0 for cards 1-10, minus for the
-- eleventh (the card that is in the hand between drawing and discarding), and the number pad twins.
local SLOT_OF_KEY = {["-"] = 11, ["kp-"] = 11}
for slot = 1, 10 do
    local digit = tostring(slot % 10)
    SLOT_OF_KEY[digit] = slot
    SLOT_OF_KEY["kp" .. digit] = slot
end

-- Picks `card`, or puts the pick back when it is the picked card already (each with its sound). The pick is
-- tied to the current revision of the hand (see update_hover).
local function toggle_selection(state, card)
    if state.selected_card == card then
        state.selected_card = nil
        sounds.play_card_select(false)
    else
        state.selected_card = card
        state.selected_revision = state.player_hand.revision
        sounds.play_card_select(true)
    end
end

-- Throws `card` onto the discard pile if the rules allow it now: our move, 11 cards, not the card that was
-- just taken from the pile. Tells the server, takes the card out of the hand and ends our turn; the card
-- then flies to the pile from where it lies (a blocking flight tagged "discard_pile", so later server
-- messages and a draw from the pile wait for it) and the sound plays when it lands.
-- Returns true when it was thrown.
local function try_discard(state, card)
    if card == state.taken_from_discard or not state.is_my_turn or #state.player_hand.cards ~= 11 then
        return false
    end

    network.send({type = "put_card_to_discard_pile", card = card.rank .. "_" .. card.suit})

    state.player_hand:remove_card(card.rank, card.suit)
    -- it flies at its normal size and upright
    card.zoom = 1
    card.tilt = 0
    state.animations:move_card(card, function()
        return state.discard_pile:get_position()
    end, layout.get_card_speed(), {
        tag = "discard_pile",
        blocking = true,
        on_finish = function()
            state.discard_pile:add_card(card)
            sounds.play_card(1)
        end
    })

    state.is_my_turn = false
    if state.selected_card == card then state.selected_card = nil end

    return true
end

-- Left button: KNOCK button, the meld arrangement button, stock, discard pile or the start of a card drag
-- (a drag that does not move is a click that picks the card, see mousereleased). Right button: next best
-- meld arrangement. A hand of 10 cards means "draw first", 11 cards means "discard (or knock) now".
function input.mousepressed(state, x, y, button)
    local hand = state.player_hand

    if button == 2 then hand:increase_index_of_combination() end
    if button ~= 1 then return end

    -- A KNOCK that is not allowed (not our turn, nothing to throw away, too much deadwood) gets the soft
    -- "no" sound.
    if ui.point_in_rect(x, y, state.layout.knock_button) then
        if knock.try_send(state) then
            sounds.play_click()
        else
            sounds.play_failure()
        end
        return
    end

    if ui.point_in_rect(x, y, state.layout.arrange_button) then
        sounds.play_click()
        hand:increase_index_of_combination()
        return
    end

    -- take card from deck (one request at a time: the card is only added when the server answers)
    if state.deck:mousepressed(x, y) then
        if state.is_my_turn and #hand.cards == 10 then
            if not state.draw_requested then
                state.draw_requested = true
                network.send({type = "get_card_from_deck"})
            end
        else
            -- not our turn, or the card for this turn is already drawn
            sounds.play_failure()
        end
    -- take card from discard pile (not while the opponent's card is still flying onto it, and not while a
    -- stock draw is pending: the server would refuse the second card, but the stock card still arrives and
    -- the hand would end up with 12 cards)
    elseif state.discard_pile:mousepressed(x, y) then
        -- with a card picked and 11 cards in the hand the pile is where the picked card goes
        if #hand.cards == 11 and state.selected_card ~= nil then
            if not try_discard(state, state.selected_card) then sounds.play_failure() end
        elseif not (state.is_my_turn and #hand.cards == 10) or state.draw_requested or
           state.animations:is_active("discard_pile") then
            sounds.play_failure()
        else
            -- Taken locally at once; taken_from_discard remembers it, because it may not be thrown back
            -- this turn.
            local card = state.discard_pile:remove_top_card()
            if card ~= nil then
                state.taken_from_discard = card
                hand:add_card(card)
                sounds.play_card(1)

                -- a game step: the turn timer starts again
                if state.turn_timer then state.turn_timer.elapsed = 0 end
                network.send({type = "get_card_from_discard_pile"})
            end
        end
    -- dragging card
    elseif state.dragging_card == nil and state.pressed_card == nil then
        for i = #hand.cards, 1, -1 do
            local card = hand.cards[i]
            if card:mousepressed(x, y) then
                local card_x, card_y = card:get_position()
                -- not a drag yet: it becomes one when the mouse moves (see input.mousemoved)
                state.pressed_card = card
                state.drag_press_x, state.drag_press_y = x, y
                state.drag_offset_x = x - card_x
                state.drag_offset_y = y - card_y
                break
            end
        end
    end
end

-- Returns how far (x, y) is from the point where the mouse was pressed on a card, in pixels (infinite when
-- there was no press).
local function distance_from_press(state, x, y)
    if state.drag_press_x == nil then return math.huge end

    return math.sqrt((x - state.drag_press_x) ^ 2 + (y - state.drag_press_y) ^ 2)
end

-- Releasing the left button ends the press or the drag. A press that did not move (see CLICK_DISTANCE) is a
-- click: it picks the card (state.selected_card), or puts the pick back when the card was already picked,
-- and the card is never treated as dragged, so it does not change its look for the click. A real drag that
-- ends on the discard pile discards the card (see try_discard; any other drop there is an invalid move:
-- not our turn, nothing drawn yet, the card just taken from the pile).
function input.mousereleased(state, x, y, button)
    local card = state.dragging_card
    local pressed = state.pressed_card

    if button == 1 then state.pressed_card = nil end

    if pressed ~= nil and button == 1 then
        if distance_from_press(state, x, y) < CLICK_DISTANCE then
            toggle_selection(state, pressed)
            -- the cursor is still on the card: it stays enlarged through the click
            state.hovered_card = pressed
            return
        end

        -- the mouse got far away without a move event: a drag that ends here
        card = pressed
    end

    if card ~= nil and state.discard_pile:mousepressed(x, y) then
        if not try_discard(state, card) then sounds.play_failure() end
    end

    if button == 1 then state.dragging_card = nil end
end

-- A press on a card turns into a drag once the mouse has moved CLICK_DISTANCE away; a dragged card follows
-- the cursor, keeping the offset at which it was grabbed.
function input.mousemoved(state, x, y)
    if state.pressed_card ~= nil and distance_from_press(state, x, y) >= CLICK_DISTANCE then
        state.dragging_card = state.pressed_card
        state.pressed_card = nil
    end

    if state.dragging_card then
        state.dragging_card:set_position(x - state.drag_offset_x, y - state.drag_offset_y)
    end
end

-- Keyboard: a digit key or minus picks that card of the hand (or puts it back), Space throws the picked
-- card onto the discard pile and Enter knocks with it. Space and Enter do nothing while no card is picked;
-- a refused throw or knock gets the soft "no" sound like the same move with the mouse. Ignored while the
-- mouse is held on a card.
function input.keypressed(state, key)
    if state.dragging_card ~= nil or state.pressed_card ~= nil then return end

    local slot = SLOT_OF_KEY[key]

    if slot ~= nil then
        local card = state.player_hand.cards[slot]
        if card ~= nil then toggle_selection(state, card) end
    elseif state.selected_card ~= nil then
        if key == "space" then
            if not try_discard(state, state.selected_card) then sounds.play_failure() end
        elseif key == "return" or key == "kpenter" then
            if not knock.try_send(state) then sounds.play_failure() end
        end
    end
end

-- (mx, my) is the cursor. The card under it is enlarged (hovered_card) and makes a soft sound when the cursor
-- comes onto it; a dragged card has no hover. The
-- pick is forgotten as soon as the hand changed in any way (a card drawn or thrown, the round ended, the
-- hand was repaired).
function input.update_hover(state, mx, my)
    local hand = state.player_hand

    if state.selected_card ~= nil and state.selected_revision ~= hand.revision then
        state.selected_card = nil
    end

    if state.dragging_card then
        state.hovered_card = nil
        return
    end

    local before = state.hovered_card
    state.hovered_card = hand:get_card_at(mx, my, state.selected_card)

    if state.hovered_card ~= nil and state.hovered_card ~= before then sounds.play_card_hover() end
end

return input
