# Steam store text

English, ready to paste. Every statement was checked against the client and the server's
`RULES.md` on 24 December 2026. When a feature changes, change the text. If the game gets a
subtitle, put it in the title field only: the texts work with either.

## Short description

Steam's page only says "limited to a few hundred characters"
([source](https://partner.steamgames.com/doc/store/page/description)); 300 is the number
developers commonly work with. This one has 245 characters:

> Four cards, face down. You saw two of them once. Swap, spy and snap your way to the lowest hand, then call QUEENS and give everyone else one last turn to beat you. A quick memory card game for 2 to 4 players, online with friends or against bots.

## About this game

> **You looked at two of your cards. Which two?**
>
> Queens is a fast online card game about memory and nerve, from the same family as Golf and Cambio. Everyone gets four cards, face down. You peek at two, once. From then on you play from memory.
>
> On your turn, draw a card. Keep it in place of one of yours, or throw it away. Low cards are good, Queens are worth nothing at all, and the lowest hand wins. When you think that is you, call **QUEENS**. Everyone else gets one more turn, and then all cards are turned over.
>
> **Cards that bite**
> Throw away a King to peek at one of your cards. Throw away a Jack to swap one of yours with somebody else's, and neither of you sees what moved. Throw away a Queen and she joins the next player's hand.
>
> **Snap!**
> When a card lands in the middle, anyone holding the same rank can throw theirs on top, on anybody's turn. Be right and you are a card lighter. Be wrong and everyone sees your card, and you draw another.
>
> **New to it?**
> The rules fit on a few short pages. Or start a practice game: two easy bots, and a hint at every step.
>
> **Play how you like**
> Make a room and send your friends the code. Press Quick Play for a table with whoever is around. Or fill the seats with bots on easy, medium or hard and practise alone.
>
> *Queens is played on our game server, so an internet connection is needed, also against bots.*

## Features

> - Online games for 2 to 4 players, private with a room code or open to everyone
> - Bots at three levels: play alone, or fill the empty seats
> - Illustrated rules you can open at any time, also in the middle of a game
> - A practice game that explains each step while you play
> - Quick Play: one button, one table
> - Snap on any player's turn
> - Room rules you choose: turn time, 4 or 6 cards, snap on or off, the price of a failed QUEENS
> - Lost your connection? Come back to the same seat and carry on
> - Playable from start to finish with a controller, or mouse and keyboard
> - Pixel-art deck, an optional CRT look, a reduced-motion setting and adjustable animation speed

### Where each one is true

| Claim | Where |
|---|---|
| 2 to 4 players, codes, public list | server `RULES.md`; `protocol.gd` `create_room` |
| Three bot levels | `protocol.gd` `BOT_LEVELS` |
| Quick Play | `menu_screen.gd` `_on_quick_play`, `protocol.gd` `quick_play` |
| Rules pages, practice game | `scripts/tutorial/`; `tests/howto_test.gd` plays the practice game against a real server |
| Snap | `game_screen.gd` `_on_snap_pressed`, server `RULES.md` "Snapping" |
| Room rules | `protocol.gd` `ROOM_OPTIONS` |
| Rejoin | `protocol.gd` `rejoin`; the server keeps a seat in a running game for 5 minutes (`GAME_RECONNECT_GRACE`) |
| Controller | `tests/pad_test.gd` plays a whole game with controller events. **Never tried with a real controller.** |
| CRT, motion, speed | `settings_panel.gd` |

### Left out on purpose

- **Steam friend invites:** the code is there, but it has never run with two real Steam
  accounts. Add "Invite Steam friends" after that test.
- **Queen variants and matches to a target score:** the game can play them (`queen_mode`,
  `target_score`), but no player can choose them in the lobby. Add them when they can.
- **Music and sound effects:** they are in the game (`assets/audio/`), but every game has
  them. Let the trailer show them.
- **Steam Deck:** Valve decides the badge. Say nothing until it is tested there.
- **"No tracking", "offline", rankings, achievements, cross-play:** the last three do not
  exist, "offline" is false, and the first belongs in the privacy policy.

## Tags and genres

Steam needs at least 5 tags and recommends up to 20; the first ones weigh most
([source](https://partner.steamgames.com/doc/store/tags)). Set them in **Store Presence >
Edit Store Page > Basic Info > Tags**, in this order:

1. Card Game 2. Multiplayer 3. Casual 4. Tabletop 5. Online PvP 6. Party Game 7. PvP
8. Pixel Graphics 9. Strategy 10. Board Game 11. Turn-Based 12. Singleplayer 13. 2D
14. Family Friendly 15. Controller 16. Indie

Not "Deckbuilder" or "Roguelike": the look will remind people of Balatro, and buyers who
expect that game refund this one. Not "Gambling" or "Poker": nothing is bet.

Genres: **Casual** first, then **Strategy**, **Indie**.

## Other fields

| Field | Value |
|---|---|
| Players | Single-player; Multi-player; PvP; Online PvP |
| Controller | "Full controller support" only after a real controller has played a whole game; until then "Partial" |
| Languages | English: interface only, no voices |
| Servers | one region, Frankfurt (Germany). Do not promise servers near players elsewhere |
| Requires internet | yes; also say it in the system requirements |
| Third-party account or DRM | none beyond Steam |
| Support | the contact email of the privacy policy |
| Privacy policy | `https://zyreoo.github.io/queens/privacy.html` once it is published |

### System requirements (draft, not measured on weak machines)

| | Windows | macOS | SteamOS + Linux |
|---|---|---|---|
| System | Windows 10, 64-bit | macOS 11 | 64-bit, glibc of the last few years |
| Graphics | OpenGL 3.3 | OpenGL 3.3 | OpenGL 3.3 |
| Memory | 2 GB | 2 GB | 2 GB |
| Storage | 200 MB | 300 MB | 200 MB |
| Network | broadband | broadband | broadband |
