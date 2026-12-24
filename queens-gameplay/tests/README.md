# Client tests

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
| `audio_test.gd` | every event has a sound, the listed files exist, the volume sliders, the music player | no |
| `credits_test.gd` | Settings > Credits: every credit and licence text is shown, and every export preset packs them | no |
| `lobby_test.gd` | Quick Play, room options, bots, kick | yes |
| `table_test.gd` | errors, leaving, snap, emotes, invites at the table | yes |
| `pad_test.gd` | a whole game with controller events only | yes |
| `howto_test.gd` | first-launch offer, every "How to play" page, a whole practice game, with a pad only | yes |
| `table_bot.gd` | whole games: with server bots, Quick Play, 2 to 4 clients | yes |
| `autoplay.gd` | two clients, a whole game, then "Play again" | yes |
| `../tools/protocol_smoke.py` | the messages alone, without Godot | yes |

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
