# Uploading builds to Steam (SteamPipe)

Source: <https://partner.steamgames.com/doc/sdk/uploading>. Placeholders: `APPID` is the
real App ID (not 480), and `APPID+1`, `APPID+2`, `APPID+3` are depot IDs. Steamworks creates
the first depot as `APPID+1` by default. Add the others in **App Admin → SteamPipe → Depots**.

## Depot layout

| Depot | Contents | Operating system (Depots page) | Launch option (Installation → General) |
|---|---|---|---|
| `APPID+1` | `build/windows/` | Windows, 64-bit | `Queens.exe` |
| `APPID+2` | `build/linux/` | Linux + SteamOS | `Queens.x86_64` |
| `APPID+3` | `build/macos/` | macOS | `Queens.app` |

What each export contains (`tools/export_all.sh`):

- **Windows:** `Queens.exe` with the PCK embedded, `libgodotsteam.windows.template_release.x86_64.dll` and `steam_api64.dll`.
- **Linux:** `Queens.x86_64` with the PCK embedded, `libgodotsteam.linux.template_release.x86_64.so` and `libsteam_api.so`. Under **Installation → Linux Runtime**, choose *Steam Linux Runtime 3.0 (sniper)*. This is the recommended runtime for Godot 4 on Steam Deck.
- **macOS:** `Queens.app`. Godot puts the GodotSteam dylibs in `Contents/Frameworks/`.

Do **not** ship `steam_appid.txt` in a depot. Steam sets the App ID itself when it launches the game.

## Folder layout for the ContentBuilder

```
steam_upload/              # anywhere outside git, e.g. ~/steam_upload
  scripts/
    app_build_APPID.vdf
    depot_build_windows.vdf
    depot_build_linux.vdf
    depot_build_macos.vdf
  output/                  # SteamPipe cache and logs
```

`ContentRoot` points straight at `queens-gameplay/build/`, so you do not copy any files.

### `scripts/app_build_APPID.vdf`

```vdf
"AppBuild"
{
	"AppID"       "APPID"
	"Desc"        "Queens 0.1.0"
	"ContentRoot" "/ABSOLUTE/PATH/TO/queens/queens-gameplay/build/"
	"BuildOutput" "../output/"
	"SetLive"     ""          // e.g. "beta" to push to a branch automatically; never "default" by script
	"Preview"     "0"         // "1" = dry run, nothing uploaded
	"Depots"
	{
		"APPID+1" "depot_build_windows.vdf"
		"APPID+2" "depot_build_linux.vdf"
		"APPID+3" "depot_build_macos.vdf"
	}
}
```

### `scripts/depot_build_windows.vdf`

```vdf
"DepotBuild"
{
	"DepotID" "APPID+1"
	"FileMapping"
	{
		"LocalPath" "windows/*"
		"DepotPath" "."
		"Recursive" "1"
	}
	"FileExclusion" "*.pdb"
}
```

### `scripts/depot_build_linux.vdf`

```vdf
"DepotBuild"
{
	"DepotID" "APPID+2"
	"FileMapping"
	{
		"LocalPath" "linux/*"
		"DepotPath" "."
		"Recursive" "1"
	}
}
```

### `scripts/depot_build_macos.vdf`

```vdf
"DepotBuild"
{
	"DepotID" "APPID+3"
	"FileMapping"
	{
		"LocalPath" "macos/*"
		"DepotPath" "."
		"Recursive" "1"
	}
}
```

Replace `APPID`, `APPID+1` and so on with the actual numbers. VDF does no arithmetic.

## Upload

1. Install steamcmd: `brew install --cask steamcmd` on macOS, or use the `ContentBuilder` from the Steamworks SDK.
2. Use a dedicated **builder** Steam account. In Steamworks, give it only the *Edit App Metadata* and *Publish App Changes To Steam* permissions. Steam Guard prompts for a code on first login.
3. Build, then upload:

```bash
queens-gameplay/tools/export_all.sh
steamcmd +login BUILDER_ACCOUNT +run_app_build "$HOME/steam_upload/scripts/app_build_APPID.vdf" +quit
```

`steamcmd` asks for the password interactively. Do not put it in scripts or in git.

4. In Steamworks, go to **SteamPipe → Builds**. Set the new build live on a private `beta` branch, test it through Steam on each platform, then promote it to `default`.

## Before the first upload

- Put the real App ID in `queens-gameplay/steam_appid.txt`. `steam_manager.gd` reads it from there; there is no second place.
- A copy started outside Steam restarts through Steam (`RELAUNCH_THROUGH_STEAM` in `steam_manager.gd`). Set it to `false` for a build without that.
- macOS: sign with a Developer ID and notarize. Godot handles this through `codesign/*` and `notarization/*` in the macOS preset. Without it, Gatekeeper may block the app for some players. Ad-hoc signing (the current preset) only works for local testing.
