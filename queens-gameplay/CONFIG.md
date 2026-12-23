# Client configuration

## Server address

The first non-empty value wins (`scripts/app_config.gd`):

1. Command line: `--server=wss://host/ws`.
2. `user://settings.cfg`, `[network] server_url`. Set in the game: click the
   version in the menu's footer 5 times, then **Advanced → Server**. Saving an
   empty field goes back to the built-in address.
3. `project.godot`, `[application]`:
   - `config/server_url` in the editor and debug exports (localhost);
   - `config/server_url.release` in **release** exports.
4. `ws://localhost:8080`, in debug builds only.

An address without a path gets `/ws`. An address without a scheme gets `ws://`.

### Before you ship

Replace the placeholder in `project.godot`:

```ini
config/server_url.release="wss://REPLACE-ME.example/ws"
```

A release build that still has the placeholder, or points to localhost, logs
an error at startup. To check a build, start it from a terminal and read the
`[Network] server_url=...` line.

## Version

`config/version` is shown in the menu. Bump it for every release, together
with the version fields in `export_presets.cfg`. The server gets it as a build
number (`1.2.3` becomes `10203`) and can refuse old builds with `MIN_BUILD`, so
it must grow with every release and each part must stay below 100.

## Steam App ID

Read from `steam_appid.txt`; see `../STEAM.md`.

## Command line

| Argument | Meaning |
|---|---|
| `--server=URL` | Server address for this run. |
| `--profile=NAME` | Separate session file, so two clients can run on one machine. |
| `--name=NAME` | Player name for this run. |
