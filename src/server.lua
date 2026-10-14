-- Authoritative game server. It runs either alone (`love . --server [--port N]`) or inside a player's
-- game when they choose "Host a game" (scenes/start_menu.lua); in both cases main.lua calls update() every
-- frame while it is running. It owns the two player peers, the current Game (game.lua) and the rematch
-- votes: every client message is validated here / in Game, and the clients only mirror what the server
-- sends back.
--
-- MESSAGE PROTOCOL
-- Transport: ENet (default port 6789, chosen when the server starts), one JSON object per packet (dkjson):
-- {"type": "<name>", ...fields}. A player can also sit at the table through an in-process peer
-- (Server.attach_local, used by the computer player, see ai/links/local.lua): the same messages, no socket.
-- A card is its name "<rank>_<suit>", e.g. "10_heart", "A_spade" (ranks 2-10 J Q K A; suits heart,
-- diamond, club, spade). A meld is a list of card names; "combinations" is a list of melds.
-- Fields shown in [brackets] are optional. Invalid or out-of-turn requests are silently ignored. Spectators
-- (see config.allow_spectators) only receive; whatever they send, apart from spectate_request, is ignored.
-- They get what the players get, as events of their own (spec_*), so that their screen can play the same
-- animations, and the whole table once when they join.
--
-- Client -> server (routed in handle_message below, rules in game.lua)
--   type                        fields                    meaning
--   turn_started                -                         the client has shown the is_my_turn: the turn
--                                                         timer starts counting now
--   get_card_from_deck          -                         draw the top stock card (draw phase)
--   get_card_from_discard_pile  -                         take the top discard card (draw phase)
--   put_card_to_discard_pile    card                      discard a card, ends the turn (discard phase)
--   knock                       discard, combinations     discard `discard` and knock with these melds
--   layoff_card                 card, meld_index          layoff phase, defender only: attach a card to the
--                                                         meld_index-th meld (1-based position in the
--                                                         knocker's combinations)
--   finish_layoff               -                         layoff phase, defender only: no more cards to lay
--   rematch_response            answer                    boolean, only valid after game_over
--   spectate_request            -                         a spectator asks for the table again (it is
--                                                         answered with spectate_state)
--
-- Server -> client (to one player unless noted)
--   type                                  fields           meaning
--   new_game                              time_factor      both: a new match starts, scores are 0
--   new_round                             time_factor      both: next round, clear the table; a deal follows.
--                                                          time_factor: the turn timer limits of the round
--                                                          are this share (0..1) of the ones in config.lua
--   get_card_from_deck                    card             you received this card (deal or draw)
--   opponent_get_card_from_deck           -                the opponent received a hidden card
--   update_discard_pile                   card             both: the face-up card that starts the round
--   is_my_turn                            answer (true), limits, hand, opponent_cards
--                                                          your turn starts (draw phase); limits =
--                                                          {fade_start, fade_full, crack, timeout}: seconds
--                                                          without a game step after which the eye turns
--                                                          red / is fully red and the screen cracks (crack
--                                                          equals fade_full) / the round is lost (see
--                                                          config.lua); hand = your
--                                                          cards (names) and opponent_cards = how many the
--                                                          opponent holds: the client compares them with
--                                                          its view and repairs it if they differ
--   opponent_turn_started                 limits          the opponent's turn clock has started (their client
--                                                          showed their turn, or waited too long): limits as
--                                                          in is_my_turn; the opponent's stress runs from now
--   sync                                  your_hand, discard_pile, opponent_cards, is_my_turn,
--                                         [taken_from_discard]
--                                                          sent after a request of yours was refused during
--                                                          the draw / discard phases (the client had applied
--                                                          it at once): the real table - your cards, the
--                                                          whole discard pile (names, bottom first), the
--                                                          size of the opponent's hand, whether it is your
--                                                          move and the card you took from the pile this
--                                                          turn; the client puts its view right
--   layoff_sync                           role ("defender"), combinations, knocker_deadwood, defender_hand
--                                                          sent to the defender after a refused layoff_card
--                                                          or finish_layoff: like layoff_phase, with the
--                                                          cards laid off so far inside the melds
--   opponent_get_card_from_discard_pile   -                the opponent took the top discard card
--   opponent_place_card_to_discard_pile   card             the opponent discarded this card
--   knock_discard                         card, mine       both: the knocker's discard; mine = you knocked
--   layoff_phase                          role, combinations, knocker_deadwood, defender_hand
--                                                          both (not after a gin): role is "knocker" or
--                                                          "defender"; the knocker's melds and leftover
--                                                          cards and the defender's hand, all face up
--   opponent_layoff                       card, meld_index to the knocker: the defender attached this card
--                                                          to that meld
--   round_result                          you_knocked, is_gin, is_undercut, [is_draw], [is_timeout],
--                                         [you_timed_out], your_deadwood,
--                                         opponent_deadwood, laid_off_value, laid_off_cards,
--                                         opponent_cards, opponent_melds, your_round_score,
--                                         opponent_round_score, your_total_score, opponent_total_score
--                                                          the round is scored (each player gets their
--                                                          own point of view; is_draw only for a draw,
--                                                          is_timeout when a player took too long and the
--                                                          opponent got the penalty points).
--                                                          opponent_cards / opponent_melds: the opponent's
--                                                          final hand, to be shown face up with its melds;
--                                                          laid_off_cards leave the defender's hand
--   game_over                             you_won, [opponent_disconnected]
--                                                          the match ended (or the opponent left)
--   opponent_declined_rematch             -                the opponent said no / left after game_over
--   spectator                             sees_all         to a spectator, once, when they join (a third
--                                                         client while config.allow_spectators is on):
--                                                         they watch and can not move; sees_all tells
--                                                         whether they see all the cards
--   spectate_state                        waiting | phase, turn, round, scores, stock, discard, hands,
--                                         sees_all, is_over, [note], [layoff]
--                                                         to a spectator when they join or ask
--                                                         (spectate_request): the whole table as it is, to
--                                                         put their view right; the events below follow.
--                                                         turn is 1 or 2 (the player to move), scores =
--                                                         {first, second}, stock = cards left, discard =
--                                                         names bottom first, hands = {{count, [cards]},
--                                                         {count, [cards]}} (cards: names, only when
--                                                         sees_all or in the layoff phase), note = {id,
--                                                         text}, layoff = {knocker, melds, deadwood};
--                                                         waiting = true when no game runs (also sent to
--                                                         the spectators when the game ends)
--   spec_new_game, spec_new_round         -                to the spectators: a new match / round, clear
--                                                         the table; spec_new_game also zeroes the scores
--   spec_deal                             player, [card]   the player (1 or 2) got a card in the deal
--   spec_discard_pile                     card             the face-up card that starts the round
--   spec_turn                             player           it is this player's move
--   spec_draw_deck                        player, [card]   the player took the top stock card
--   spec_draw_discard                     player, card     the player took the top card of the pile
--   spec_discard                          player, card     the player discarded this card
--   spec_knock_discard                    player, [card]   the player knocked: this card goes face down onto
--                                                         the pile
--   spec_layoff_phase                     knocker, melds, deadwood, hands
--                                                         the layoff starts: the cards of both players are
--                                                         face up (hands = {first's names, second's names})
--   spec_layoff_card                      player, card, meld_index
--                                                         the defender attached a card to a meld
--   spec_round_result                     lines, scores, hands
--                                                         the round is scored: lines = texts to show (the
--                                                         heading first), scores = the totals, hands =
--                                                         {{cards, melds}, {cards, melds}} the final hands
--                                                         face up, melds first
--   spec_game_over                        winner, scores   the match ended (winner is 1 or 2)
--                                         In the spec_ messages [card] is only there when
--                                         config.spectators_see_all is on, for a card the players are not
--                                         told of (the stock, the knock).
--
-- Typical order: new_game, then 10 x (get_card_from_deck + opponent_get_card_from_deck),
-- update_discard_pile, is_my_turn; turns repeat (draw, then discard or knock). A knock sends knock_discard,
-- then either round_result (gin) or layoff_phase to both (the defender sends layoff_card any number of
-- times, the knocker gets opponent_layoff for each) and, after finish_layoff, round_result. After
-- round_result: new_round and a new deal, or game_over once someone reached 100 points. A refused request
-- is answered with sync (play phases) or layoff_sync (layoff phase), at most five times a second.

require 'server_deck'
require 'game'

local enet = require "enet"
local json = require "dkjson"
local config = require "config"

-- If console output shows up late when stdout is redirected, call io.stdout:setvbuf("line") here.

-- ENet host (nil while the server is not running or runs for local players only); is_local: the server was
-- started with start_local (no ENet at all); the two seats (ENet peers or local peers, nil while empty); the
-- running Game; rematch_state[peer] = true once that player answered "yes" after the match ended.
local host
local is_local = false
local player1
local player2
local game
local rematch_state

-- The spectators (peers that only watch, see config.allow_spectators).
local spectators = {}

-- Sends an event of the game (a table, see Game:notify_spectators) to all spectators. A card that the players
-- are not told of (is_private) is left out unless the spectators see all the cards.
local function send_to_spectators(event)
    if #spectators == 0 then return end

    if event.is_private and config.spectators_see_all ~= true then event.card = nil end
    event.is_private = nil

    local message = json.encode(event)
    for _, peer in ipairs(spectators) do peer:send(message) end
end

-- Tells the spectators that no game runs (a player left, a rematch was refused).
local function send_waiting_to_spectators()
    local message = json.encode({type = "spectate_state", waiting = true})
    for _, peer in ipairs(spectators) do peer:send(message) end
end

-- The module table: start / stop / is_running / update.
local Server = {}

-- Starts a fresh match for the two seated players: new Game with a newly shuffled deck, clears the rematch
-- votes, announces "new_game" to both and deals the first round.
local function start_new_match()
    game = Game(player1, player2, ServerDeck())
    game.spectate_listener = send_to_spectators
    rematch_state = nil

    send_to_spectators({type = "spec_new_game"})

    local message = json.encode({
        type = "new_game",
        time_factor = game.time_factor
    })
    print("Send:", message)
    player1:send(message)
    player2:send(message)

    game:start_game()
end

-- Returns the message that shows the table to spectators now: the snapshot of the running game, or "waiting"
-- when there is none.
local function build_spectator_message()
    if game == nil then return json.encode({type = "spectate_state", waiting = true}) end

    return json.encode(game:get_spectator_view(config.spectators_see_all == true))
end


-- True when `peer` is one of the spectators.
local function is_spectator(peer)
    for _, spectator in ipairs(spectators) do
        if spectator == peer then return true end
    end

    return false
end

-- Takes `peer` in as a spectator: it is told so (and whether it sees all the cards) and gets the table.
local function add_spectator(peer)
    table.insert(spectators, peer)

    peer:send(json.encode({type = "spectator", sees_all = config.spectators_see_all == true}))
    peer:send(build_spectator_message())
end

-- Handles "rematch_response" from `peer`; only meaningful once the match is over. "No" disconnects that
-- player, tells the other one and frees the seat; when both answered "yes" a new match starts.
local function handle_rematch_response(peer, wants_rematch)
    if game == nil or not game.is_over_game then return end
    if peer ~= player1 and peer ~= player2 then return end

    if not wants_rematch then
        local opponent = (peer == player1) and player2 or player1

        if opponent ~= nil then
            local message = json.encode({type = "opponent_declined_rematch"})
            print("Send:", message)
            opponent:send(message)
        end

        -- Graceful disconnect; the later "disconnect" event is ignored because the peer no longer holds a
        -- seat.
        peer:disconnect()

        -- Keep the remaining player in seat 1 so the next client to connect takes seat 2.
        if peer == player1 then
            player1 = player2
        end
        player2 = nil
        game = nil
        rematch_state = nil
        send_waiting_to_spectators()
        return
    end

    rematch_state = rematch_state or {}
    rematch_state[peer] = true

    if player1 and player2 and rematch_state[player1] and rematch_state[player2] then
        start_new_match()
    end
end

-- A peer's connection ended. A spectator just leaves. If it was a player, the other one wins by forfeit
-- ("game_over" with opponent_disconnected) or, when the match was already over, is told that no rematch will
-- happen. The Game is dropped and the remaining player moves to seat 1.
local function handle_disconnect(peer)
    for i, spectator in ipairs(spectators) do
        if spectator == peer then
            table.remove(spectators, i)
            return
        end
    end

    local was_player1 = (peer == player1)
    local was_player2 = (peer == player2)

    if not was_player1 and not was_player2 then return end

    if game ~= nil then
        local winner = was_player1 and player2 or player1

        if winner ~= nil then
            if not game.is_over_game then
                local message = json.encode({type = "game_over", you_won = true, opponent_disconnected = true})
                print("Send:", message)
                winner:send(message)
            -- The match was already over: the leaver simply can't answer the rematch question any more.
            else
                local message = json.encode({type = "opponent_declined_rematch"})
                print("Send:", message)
                winner:send(message)
            end
        end
    end

    game = nil
    rematch_state = nil
    send_waiting_to_spectators()

    if was_player1 then
        player1 = player2
        player2 = nil
    else
        player2 = nil
    end
end

-- Decodes one client packet and routes it. Bad JSON, unknown peers and messages while no game runs are
-- ignored; the Game itself checks whose turn it is and which phase we are in.
local function handle_message(peer, data)
    local ok, message = pcall(json.decode, data)
    if not ok or type(message) ~= "table" or type(message.type) ~= "string" then return end

    if is_spectator(peer) then
        if message.type == "spectate_request" then peer:send(build_spectator_message()) end
        return
    end

    if peer ~= player1 and peer ~= player2 then return end

    if message.type == "rematch_response" then
        handle_rematch_response(peer, message.answer == true)
        return
    end

    if game == nil then return end

    if message.type == "turn_started" then
        game:turn_started(peer)
    elseif message.type == "get_card_from_deck" then
        game:get_card_from_deck(peer)
    elseif message.type == "put_card_to_discard_pile" then
        game:put_card_to_discard_pile(peer, message.card)
    elseif message.type == "get_card_from_discard_pile" then
        game:get_card_from_discard_pile(peer)
    elseif message.type == "knock" then
        game:knock(peer, message.discard, message.combinations)
    elseif message.type == "layoff_card" then
        game:layoff_card(peer, message.card, message.meld_index)
    elseif message.type == "finish_layoff" then
        game:finish_layoff(peer)
    end
end

-- Dispatches one ENet event: "connect" takes the first free seat (a third client becomes a spectator when
-- config.allow_spectators is on and there is room, else it is rejected), "receive" goes to handle_message,
-- "disconnect" to handle_disconnect. Starts a match as soon as both seats are full.
local function handle_event(event)
    if event.type == "connect" then
        print("Player connected:", event.peer)
        if player1 == nil then
            player1 = event.peer
        elseif player2 == nil then
            player2 = event.peer
        elseif config.allow_spectators and #spectators < config.max_spectators then
            print("Spectator connected:", event.peer)
            add_spectator(event.peer)
        else
            print("Rejecting extra connection:", event.peer)
            event.peer:disconnect()
        end
    elseif event.type == "receive" then
        print("Received:", event.data, event.peer)
        handle_message(event.peer, event.data)
    elseif event.type == "disconnect" then
        print("Player disconnected:", event.peer)
        handle_disconnect(event.peer)
    end

    if player1 and player2 and game == nil then
        start_new_match()
    end
end

-- Starts listening on `port` (default 6789) on all interfaces, or only on `address` (e.g. "127.0.0.1" for a
-- game against the computer on this very computer), and forgets any previous match. Returns true, or false
-- and a message when the port can't be used (e.g. another server already holds it).
function Server.start(port, address)
    port = port or 6789

    Server.stop()

    local ok, new_host = pcall(enet.host_create, (address or "*") .. ":" .. port)
    if not ok or new_host == nil then
        print("ERROR: can't start the server on port " .. port .. " (is another server already running?)")
        return false, "Can't use port " .. port .. ": it is probably taken"
    end

    host = new_host
    print("Server started on port " .. port)
    return true
end

-- Starts a server with no port at all: only players added with attach_local can sit at it (the computer
-- player, tests, self-play). Forgets any previous match. Always succeeds.
function Server.start_local()
    Server.stop()

    is_local = true
    print("Server started (local players only)")
    return true
end

-- Seats a local player (an object with send(self, text), disconnect(self) and disconnect_now(self); see
-- ai/links/local.lua) exactly as a network connection would be: the first free seat, and the match starts
-- as soon as both seats are taken (the deal is sent inside this call). A third player is turned away with
-- disconnect(). Does nothing and returns false when the server is not running.
function Server.attach_local(peer)
    if not Server.is_running() then return false end

    local ok, err = pcall(handle_event, {type = "connect", peer = peer})
    if not ok then print("ERROR while seating a local player:", err) end

    return ok
end

-- A message (JSON text) from a local player; it goes through the same checks as a network packet.
function Server.receive_local(peer, text)
    local ok, err = pcall(handle_message, peer, text)
    if not ok then print("ERROR while handling a local message:", err) end
end

-- A local player leaves the table, like a lost connection.
function Server.detach_local(peer)
    local ok, err = pcall(handle_event, {type = "disconnect", peer = peer})
    if not ok then print("ERROR while removing a local player:", err) end
end

-- Disconnects both players at once and closes the port; safe to call when nothing is running.
function Server.stop()
    if host == nil and not is_local then return end

    for _, peer in ipairs({player1 or false, player2 or false}) do
        if peer then pcall(peer.disconnect_now, peer) end
    end
    for _, peer in ipairs(spectators) do pcall(peer.disconnect_now, peer) end

    if host ~= nil then
        pcall(host.flush, host)
        if host.destroy then pcall(host.destroy, host) end
    end

    host = nil
    is_local = false
    player1 = nil
    player2 = nil
    game = nil
    rematch_state = nil
    spectators = {}
end

-- True between start() (or start_local()) and stop().
function Server.is_running()
    return host ~= nil or is_local
end

-- Per-frame work (dt in seconds): drains all pending ENet events (non-blocking) and runs the game's turn
-- timer. Each event runs under pcall so one bad message cannot take the whole server down.
function Server.update(dt)
    if host == nil and not is_local then return end

    local event = host and host:service(0)

    while event do
        local ok, err = pcall(handle_event, event)
        if not ok then
            print("ERROR while handling event:", err)
        end

        event = host:service(0)
    end

    if game ~= nil then
        local ok, err = pcall(game.update, game, dt)
        if not ok then
            print("ERROR in the turn timer:", err)
        end
    end
end

return Server
