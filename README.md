# Gin-Rummy

The gin rummy game implemented using the LÖVE engine.

## Build

Use src/build.bat to build the project.

## Run

Run the program without arguments for the game. More options exist:

- `--server [--port N]` starts only the game server (port 6789 by default), without a window.
- `--connect host:port` skips the menus and joins that server at once.
- `--bot [easy|medium|strong|random]` (with `--server`) seats a computer player at the server's second seat
  (medium by default), so one player can connect and play against it. The computer player lives in
  `src/ai/` (see `CLAUDE.md`).

## Controls

- In the horror mode the mouse cursor is a small eye that shuts while you hold a mouse button, in the unicorn
  mode it is a unicorn horn (SETTINGS can bring the standard arrow back).
- A card under the cursor grows a little; a card you drag grows more, leans the way you pull it (the faster,
  the more, up to a limit) and is drawn above everything else.
- Click a card to pick it: it stays lifted until you click it again (or another card). A click on the discard
  pile then throws the picked card away, and **KNOCK** knocks with it (the number above the button is the
  deadwood you would be left with). You can also drag a card onto the discard pile.
- The keyboard does the same: `1`-`9` and `0` pick the first ten cards of your hand, `-` the eleventh,
  `Space` throws the picked card away and `Enter` knocks with it (both do nothing while no card is picked).
  Any change of the hand (drawing, discarding) puts the pick back.
- The button under KNOCK (and the right mouse button) shows the next of the equally good meld arrangements.
- The number under the stock is how many cards are left in it, and the pile gets thinner as it runs out.
- **SETTINGS** (start menu and pause menu): fullscreen, the old-television effect, sound mode
  and volumes, and the atmosphere: horror (an eye, a heartbeat, unsettling effects), standard (a lamp that
  burns in your turn and hums louder the longer you take, an ordinary mouse cursor) or unicorn (a pink table
  over which rainbows crawl like snakes, in the menus too, a pink and violet unicorn with three stars on its
  thigh that sleeps in the opponent's turn and in yours does things of its own: grazes, thinks of a rainbow,
  plays with a butterfly, sniffs a flower or draws a card suit in the air with its horn, and watches an
  hourglass of sparkles run out when you take too long and the glass has not cracked yet; a unicorn horn
  instead of the mouse arrow and a neigh once when your time is running out). They are saved in `settings.json` in the save
  directory and kept between runs; **RESET TO DEFAULTS** puts everything back.
- In the layoff screen click a card to pick it and click a meld to lay the card on it (or drag it there).

## Play against the computer

**PLAY VS COMPUTER** in the start menu starts a game against the computer at once (the server listens on this
computer only); the button next to it chooses its strength: **easy** (a beginner that makes mistakes),
**medium** (keeps its deadwood low, knocks as soon as it may, slips now and then) and **strong** (works out the expected
deadwood of every discard from the cards it has not seen, reads which cards you take from the pile and picks
the moment to knock). The computer "thinks" for `ai_think_min`..`ai_think_max` seconds before a move.

## Connect

The start menu offers two ways to play:

- **Join a game**: enter the IP address and the port of the other player's (or a dedicated) server.
- **Host a game**: choose a port and the game starts a server on your computer and puts you in the room.
  The screen shows the address the other player has to enter. In the same network or a VPN use the first
  address; over the internet the (UDP) port has to be forwarded on your router.

For the game to work, users and the server must be able to reach each other.

## Settings

The tunable numbers are in `src/config.lua`: the turn timer (when the stress of the player starts to grow, when
it is at its highest - and at that very moment the glass cracks - when the round is lost by waiting and how
many points the opponent gets for it) and a few common values. The numbers of the horror atmosphere are in
`src/client/horror/config.lua`. The values in the files are small, for debugging. To change them without
rebuilding, create a file `user_config.lua` in the game's save directory that returns a table with the keys to
change (of either file), for example
`return {idle_warning_start = 20, idle_warning_full_delay = 25, idle_loss_delay = 5}` (the stress starts to
grow at 20 s, is at its highest and the glass cracks at 45 s, and the round is lost at 50 s). The server
enforces the timeout and sends the numbers to the clients, so the settings of the player who hosts the game
count.

### Server settings

When you host a game the **HOST A GAME** screen lets you set the port and, with three sliders, the time each
phase of a turn lasts (when the tension starts to grow - the eye reddens, the lamp hums louder, the unicorn
watches the sand run -, after how long more the glass cracks, and how long after the crack the round is
lost). Below them are the spectator settings (see "Spectators"). These are all a host can change on the
screen; the other numbers of `src/config.lua` can be changed with `user_config.lua` (see above). A dedicated server (`love . --server --port 6789`) uses
`config.lua` and `user_config.lua` of the machine that runs it. The settings only count on the machine that
runs the server. The atmosphere (horror or standard) is not a server setting: every player picks their own in SETTINGS, and the
two players of one game may well have different ones.

### Spectators

With the check box **Allow spectators** on the host screen, everybody who joins after the two players is a
spectator instead of being turned away (up to `max_spectators` = 8). A spectator only watches, and sees the same
animations as the players: the deal, the cards flying from the stock and to the discard pile, the knock with
its pause, the layoff with the cards laid off on the melds, the result of every round on a banner, the scores
and whose turn it is. The choice **Spectators see** says what they see: **TABLE ONLY** (the hands
are face down, as they would be to somebody standing by the table; in the layoff phase the cards are face up
for everybody, as for the players) or **ALL CARDS** (both hands face up). With all cards the screen warns
that a spectator can tell a player the cards of the opponent, which is cheating, so use it only with people
you trust. A dedicated server takes `allow_spectators` and `spectators_see_all` from its `config.lua` or
`user_config.lua`.

The pause menu (ESC) has SETTINGS (which has the sound mode: all sounds, essential only - cards, button
clicks, picking a card, heartbeat or lamp hum, glass, invalid moves - or none, and the volumes) and MAIN MENU.
Buttons click, a card makes a soft rustle when the cursor comes onto it and a soft tap when you pick it. The
standard and the unicorn atmospheres have background music that plays everywhere, also in the menus (its
volume is in SETTINGS; only when all sounds are on). The card sway can't be switched off.

### Unsettling effects

The creepy extras are in `src/client/horror/config.lua`; they work at any stage of the game (for debugging) and
each has its own switch. They are on in the horror atmosphere only (the player's own choice in SETTINGS) and
`horror_intensity` (0..1) scales them. `darkness_unlit` sets how dark the part without light is. In the game and the layoff scene the table is never evenly lit: the light follows the turn and both players' sides are lit when all cards are open (round result, end of the match, layoff), with the corners always dark. The menus have the plain cloth. Barely visible pairs of
eyes in the dark half (`watchers_*`), a faint hum that comes and goes and muffled opponent sounds (`ambient_*`, `room_reverb`), a very rare
muffled knock (`knock_*`),
a rare phantom card rustle (`phantom_*`), kings and queens that glance at the cursor (`face_gaze_*`),
restless cards and a breathing stock (`card_nervousness`, `opponent_restlessness`, `deck_breathing`),
the eye now and then opening a slit in the opponent's turn for a second (`eye_peek_*`), the opponent's
heartbeat (`opponent_heartbeat_*`) and turn timers that get shorter every few rounds for both players
(`timer_shrink_*`; the server decides, so the host's values count).

<img width="1919" height="1199" alt="изображение" src="https://github.com/user-attachments/assets/e26aeda8-8997-45b5-b1cd-420c5cba1570" />

## Game Recordings

<img width="800" height="241" alt="hover_cards" src="https://github.com/user-attachments/assets/c7539d6f-fa3b-48c2-af9a-68d4ba70d0e5" />

<img width="800" height="504" alt="" src="https://github.com/user-attachments/assets/e45d9b4a-3ac7-49d7-ae3e-0c80f20cbe7d" />

<img width="800" height="500" alt="end" src="https://github.com/user-attachments/assets/79b903ba-76f2-4033-a461-7de11d8f9e95" />

<img width="800" height="498" alt="" src="https://github.com/user-attachments/assets/8858a468-7ab3-4bf1-836d-128426c8c9c9" />
