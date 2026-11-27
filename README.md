# Gin-Rummy

The gin rummy game implemented using the LÖVE engine.

## AI Assistance

This project was developed with the assistance of AI tools.

## Build

Use src/build.bat to build the project.

## Run

Run the program without arguments for the game. More options exist:

- `--server [--port N]` starts only the game server (port 6789 by default), without a window.
- `--connect host:port` skips the menus and joins that server at once.
- `--bot [easy|medium|strong|random]` (with `--server`) seats a computer player at the server's second seat
  (medium by default), so one player can connect and play against it.

## Controls

- Click a card to pick it: it stays lifted until you click it again (or another card). A click on the discard
  pile then throws the picked card away, and **KNOCK** knocks with it (the number above the button is the
  deadwood you would be left with). You can also drag a card onto the discard pile.
- The keyboard does the same: `1`-`9` and `0` pick the first ten cards of your hand, `-` the eleventh,
  `Space` throws the picked card away and `Enter` knocks with it (both do nothing while no card is picked).
  Any change of the hand (drawing, discarding) puts the pick back.
- The button under KNOCK (and the right mouse button) shows the next of the equally good meld arrangements.
- The number under the stock is how many cards are left in it, and the pile gets thinner as it runs out.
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
many points the opponent gets for it) and a few common values.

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
spectator instead of being turned away (up to `max_spectators` = 8). The choice **Spectators see** says what they see: **TABLE ONLY** (the hands are face down, as they would be to somebody standing by the table; in the layoff phase the cards are face up
for everybody, as for the players) or **ALL CARDS** (both hands face up).

## Game Recordings
![cards](media/cards.gif)

https://github.com/user-attachments/assets/758069fa-3701-4d2f-8f41-f1bfad2ae63b

https://github.com/user-attachments/assets/e15a2400-6e21-4b1a-9a73-f296f221daa9

https://github.com/user-attachments/assets/633100f6-5f12-491e-b57e-a946b1fc1d1f






