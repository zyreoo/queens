# Client tests

Every test needs an entry in `run_all.sh`; a test that is not there never runs.
Everything runs headless. `run_all.sh` is what CI runs
(`.github/workflows/client.yml`):

```bash
GODOT=/path/to/godot tests/run_all.sh offline
GODOT=/path/to/godot SERVER_BIN=/path/to/queens-server tests/run_all.sh online
```

Build the server in its own repository with `go build -o queens-server
./cmd/server`. The online part also needs Python with `websockets`.

| Test | What it checks | Server |
|---|---|---|
| `load_test.gd` | every script compiles, every scene loads | no |
| `logic_test.gd` | config, protocol, settings, prompts | no |
| `net_test.gd` | connection, heartbeat, reconnect, hello, Steam ticket, against a small server inside the test | no |
| `lifecycle_test.gd` | a phone app goes to the background and back, the back button | no |
| `privacy_test.gd` | "Delete my data", with a small server inside the test | no |
| `quality_test.gd` | the mobile quality preset | no |
| `bg_motion_test.gd` | the table background: speed, reduced motion, cross-fade | no |
| `table_states_test.gd` | the table and the result fed with states made here: SNAP, hands of 0 to 12 cards, Queen modes, locked hands, match totals, at 1920x1080, 1280x800 and on a phone | no |
| `custom_test.gd` | Classic / Custom, presets, the card-count rule, lobbies of 3 to 16 players, a server without custom games, at 1920x1080 and on a small phone | no |
| `touch_audit.gd` | 44 pt targets, safe areas and overlaps at the sizes in `touch_sizes.sh`; `../tools/touch_audit.sh [folder]` runs it in windows and takes pictures | no |
| `export_guard_test.sh` | `tools/export_all.sh` refuses a release build with placeholders | no |
| `audio_test.gd` | every event has a sound, the listed files exist, the volume sliders, the music player | no |
| `credits_test.gd` | Settings > Credits: every credit and licence text is shown, and every export preset packs them | no |
| `custom_room_test.gd` | every preset as a real room and a dealt game, up to 16 seats; on a server without `custom_games`, that nothing of it is offered | yes |
| `lobby_test.gd` | Quick Play, room options, bots, kick | yes |
| `table_test.gd` | errors, leaving, snap, emotes, invites at the table | yes |
| `pad_test.gd` | a whole game with controller events only | yes |
| `howto_test.gd` | first-launch offer, every "How to play" page, a whole practice game, with a pad only | yes |
| `privacy_room_test.gd` | "Delete my data" from the lobby and the menu; erases settings, so it needs an empty HOME | yes |
| `table_bot.gd` | whole games: with server bots, Quick Play and its lobby without a host, both Queen modes, 2 to 4 clients | yes |
| `autoplay.gd` | two clients, a whole game, then "Play again" | yes |
| `../tools/protocol_smoke.py` | the messages alone, without Godot | yes |

`PROTOCOL_MD=/path/to/queens-server-go/PROTOCOL.md` makes `logic_test.gd` also check
that the client has a text for every error code in that file.

Godot exits 0 even after a script error, so look for `SCRIPT ERROR` in the log
when you run a test by hand. `run_all.sh` does.

## The secret CI needs

The server repository is private. Without the secret `SERVER_DEPLOY_KEY` the
`online` job only prints a warning and passes, so **green does not mean that
games were played** until it is set. To set it up, once:

1. `ssh-keygen -t ed25519 -N "" -C queens-ci -f queens-ci`
2. In `queens-server-go`: Settings > Deploy keys > Add deploy key, paste
   `queens-ci.pub`, leave "Allow write access" off.
3. In `queens`: Settings > Secrets and variables > Actions > New repository
   secret, name `SERVER_DEPLOY_KEY`, paste the file `queens-ci`.
4. Delete both files.

The key can only read that one repository.
