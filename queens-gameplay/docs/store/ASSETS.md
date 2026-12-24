# Store images

What Steam asks for, from Valve's documentation on 24 December 2026:
[store](https://partner.steamgames.com/doc/store/assets/standard),
[library](https://partner.steamgames.com/doc/store/assets/libraryassets),
[icons](https://partner.steamgames.com/doc/store/assets/community),
[rules](https://partner.steamgames.com/doc/store/assets/rules),
[trailer](https://partner.steamgames.com/doc/store/trailer).
Since August 2024 the old, smaller sizes are refused.

## The list

Files are in `capsules/` (the logo now on `main`) and `capsules-card-logo/` (the logo from
[zyreoo/queens#45](https://github.com/zyreoo/queens/pull/45)). Upload one set, the one whose
logo the game ships with.

| Steam's name | Size | Needed | File | Good enough? |
|---|---|---|---|---|
| Header Capsule | 920x430 | yes | `header_capsule_920x430.png` | **Draft.** Fine for "Coming Soon", worth a designer |
| Small Capsule | 462x174 | yes | `small_capsule_462x174.png` | **Usable.** Logo only, readable small; this is the one seen most |
| Main Capsule | 1232x706 | yes | `main_capsule_1232x706.png` | **Draft**, needs a designer most |
| Vertical Capsule | 748x896 | yes | `vertical_capsule_748x896.png` | **Draft** |
| Screenshots | at least 5, 1920x1080 or more, 16:9, gameplay only; at least 4 marked suitable for all ages | yes | `screenshots/` | **Good**, but retake before launch, see below |
| Page Background | 1438x810 | no | `page_background_1438x810.png` | **Good** |
| Library Capsule | 600x900 | yes | `library_capsule_600x900.png` | **Draft** |
| Library Header | 920x430 | yes | `library_header_920x430.png` | **Draft**, same picture as the header |
| Library Hero | 3840x1240 PNG, no text, middle 860x380 kept calm | yes | `library_hero_3840x1240.png` | **Draft.** Correct, but plain: marble and two groups of cards |
| Library Logo | transparent PNG, 1280 wide and/or 720 tall | yes | `library_logo_1280x*.png` | **Good** if the logo stays |
| Shortcut Icon | 256x256 or 512x512, ICO or PNG; ICNS as well for macOS | yes | `shortcut_icon_512x512.png`, `../../export_icons/icon.icns` | **Placeholder.** The crown matches neither logo |
| App Icon | 184x184 JPG | yes | `app_icon_184x184.jpg` | **Placeholder**, same crown |
| Trailer | up to 1920x1080, 30 or 60 fps, 5,000+ Kbps, H.264 + AAC | yes | none | **The owner records it**: [`TRAILER.md`](TRAILER.md) |

Rules for every capsule: only artwork, the game's name and an official subtitle. No
scores, awards, discounts, "wishlist now", or other products; suitable for age 13.
If the game gets a subtitle, it belongs in the logo art and all capsules are redrawn.

## My honest view

The screenshots show the real game and can be used as they are. The capsules follow the
rules and look like the game, but they are a collage of cards and marble with no idea of
their own, and the capsule decides whether anybody clicks. If money goes into one thing, it
is a capsule artist: main, header, vertical and library capsule plus an icon. Give them
`capsules/` as the brief, and ask for files without AI-made parts and for the right to use
the art commercially.

Two faults to know about before paying for anything:

- **The small corner sign of every spade is drawn as a club.** `tools/gen_deck.py` shrinks
  the spade to 7 pixels and it comes out identical to the club. It is a fault in the game's
  cards, so it shows in the screenshots and on the Queen of Spades in the capsules too.
  Fix the deck first, then redraw the capsules and retake the screenshots.
- The four Queens are Canva AI output (see [`LICENCES.md`](LICENCES.md)).

## Screenshots

Upload in this order; the first ones are seen most.

| File | Shows | Upload? |
|---|---|---|
| `1_table.jpg` | Your turn: a ten drawn, two of your own cards seen, a Jack on the pile | yes |
| `2_queens_call.jpg` | You call QUEENS, last round begins | yes |
| `3_snap.jpg` | A right snap, the card flying to the pile | yes |
| `4_result.jpg` | All hands turned over, you win with 5 points | yes |
| `5_your_turn.jpg` | "YOUR TURN", with the QUEENS button lit | yes |
| `6_lobby.jpg` | A private table with its code and room options | maybe: Valve wants gameplay, not menus |
| `7_menu.jpg` | Quick Play, create a room, public rooms | rather not, for the same reason |

The five "yes" pictures are the minimum Steam accepts, and all five suit all ages.

Saved as JPG at high quality to keep the repository small; Steam takes both. All are frames of one real four-player game on a local server, taken by
`tools/store_shots.sh`; three of the players are scripts. One thing is hidden: the menu's
footer, which prints the server's address ("Connected to wss://...") under the room list.
Players will see that line in the finished game too; it is worth taking out of the menu.

**Retake them** (one command, about three minutes) after the new logo, the tutorial button
and the table changes are merged:

```bash
SERVER_BIN=/path/to/queens-server queens-gameplay/tools/store_shots.sh /tmp/queens-shots
```

Redraw the capsules:

```bash
python3 queens-gameplay/tools/make_capsules.py
```
