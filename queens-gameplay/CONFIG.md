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

Release builds use the live server, set in `project.godot`:

```ini
config/server_url.release="wss://queens-server.fly.dev/ws"
```

The menu and the reconnect panel call it "the server"; only an address set by
hand (1 or 2 above) is shown to the player. A release build with a placeholder, or points to localhost, logs
an error at startup. To check a build, start it from a terminal and read the
`[Network] server_url=...` line.

## App identity

| What | Where | Now | Set it to |
|---|---|---|---|
| Bundle ID / package name | `export_presets.cfg`: `package/unique_name` (both Android presets), `application/bundle_identifier` (iOS, macOS) | `com.CHANGEME.queens` | A reversed domain you own. **It cannot change after the first store release.** |
| Apple Team ID | iOS preset: `application/app_store_team_id` | `CHANGEME00` | The 10 characters from developer.apple.com, Membership |
| Icon | `icon.svg`, then run `tools/make_icons.sh` | The crown from `assets/logo_mark.png` | The final icon. Its background element needs `id="bg"`. |
| Game name | `project.godot`: `config/name`; presets: `package/name`, `application/product_name` | `Queens` | The final name, if it changes |

`tools/build_android.sh release` and `tools/build_ios.sh release` refuse to
build while a placeholder is left or the release server is not `wss://`.

## Links

`project.godot`, `[application]`. A link that still holds a placeholder is not shown.

| Setting | Used by |
|---|---|
| `config/privacy_url` | Privacy panel. A public https page, made from `docs/PRIVACY-POLICY.md` by `tools/make_site.py` and served by GitHub Pages from the repository's `docs/` folder. `make_site.py --check` fails while a fact is missing. Mobile release builds need it. |
| `config/store_url.android`, `config/store_url.ios` | "Get the update" on the Update required dialog. The iOS id exists once the app is created in App Store Connect. |

## Version

`config/version` is shown in the menu. Bump it for every release, together
with the version fields in `export_presets.cfg` (`version/name`,
`application/short_version`, `application/file_version`, ...). The build number
(`version/code` on Android, `application/version` on iOS) must grow with
**every** store upload.

The server gets `config/version` as a build number (`1.2.3` becomes `10203`) and
can refuse old builds with `MIN_BUILD`, so it must grow with every release and each
part must stay below 100.

## The user:// folder

Pinned by `config/custom_user_dir_name="Queens"`, so renaming the game does not
lose the players' settings and session: `~/Library/Application Support/Queens`,
`%APPDATA%\Queens`, `~/.local/share/Queens`. Older dev builds used
`Godot/app_userdata/queens-gameplay`; nothing is migrated from there.

## Android upload key

Create it once and keep it, with a backup, outside the repo:

```bash
keytool -genkeypair -v -keystore ~/queens-upload.keystore -alias queens -keyalg RSA -keysize 4096 -validity 10000
```

The release script reads `GODOT_ANDROID_KEYSTORE_RELEASE_PATH`,
`GODOT_ANDROID_KEYSTORE_RELEASE_USER` (the alias) and
`GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD` from the environment. Never write them
into `export_presets.cfg`.

## Steam App ID

Read from `steam_appid.txt`; see `../STEAM.md`.

## Command line

| Argument | Meaning |
|---|---|
| `--server=URL` | Server address for this run. |
| `--profile=NAME` | Separate session file, so two clients can run on one machine. |
| `--name=NAME` | Player name for this run. |
