#!/usr/bin/env bash
# Export Queens for every Steam platform (mobile: build_android.sh / build_ios.sh).
#
# Usage (from anywhere):
#   queens-gameplay/tools/export_all.sh            # all presets, release
#   queens-gameplay/tools/export_all.sh macOS      # only the named preset(s)
#   GODOT=/path/to/godot queens-gameplay/tools/export_all.sh
#   DEBUG=1 queens-gameplay/tools/export_all.sh    # --export-debug instead
#   ALLOW_INSECURE=1 queens-gameplay/tools/export_all.sh   # release build for local tests only
#
# A release export stops before it touches anything while config/server_url.release is a
# placeholder or not wss://, steam_appid.txt is 480 (Valve's test app) or a bundle id
# contains CHANGEME.
#
# Requires Godot 4.4+ (tested with 4.8.stable) and the matching export templates
# (Editor > Manage Export Templates, or the .tpz from godotengine.org).
# Output: queens-gameplay/build/<platform>/ (git-ignored).
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ -z "${GODOT:-}" ]]; then
  if command -v godot >/dev/null 2>&1; then
    GODOT="$(command -v godot)"
  elif [[ -x "/Applications/Godot.app/Contents/MacOS/Godot" ]]; then
    GODOT="/Applications/Godot.app/Contents/MacOS/Godot"
  else
    echo "Godot not found. Install Godot 4.4.x or set GODOT=/path/to/godot." >&2
    exit 1
  fi
fi

VERSION="$("$GODOT" --version 2>/dev/null || true)"
echo "Using $GODOT ($VERSION)"
if [[ "$VERSION" != 4.* ]]; then
  echo "Warning: Queens needs Godot 4.4 or newer (GodotSteam GDExtension minimum)." >&2
fi
echo "Export templates must match this exact version (Editor > Manage Export Templates)."

# Preset names as in export_presets.cfg; output goes to its export_path (build/<platform>/).
PRESETS=("Windows Desktop" "Linux" "macOS")

out_dir() {  # bash 3.2 (macOS) has no associative arrays
  case "$1" in
    "Windows Desktop") echo windows ;;
    "Linux") echo linux ;;
    "macOS") echo macos ;;
    *) echo "" ;;
  esac
}

if [[ $# -gt 0 ]]; then
  PRESETS=("$@")
fi

MODE="--export-release"
[[ "${DEBUG:-0}" == "1" ]] && MODE="--export-debug"

cd "$PROJECT_DIR"

if [[ "$MODE" == "--export-release" ]]; then
  if [[ "${ALLOW_INSECURE:-0}" == 1 ]]; then
    echo "Warning: ALLOW_INSECURE=1, release checks skipped. Do not publish this build." >&2
  else
    source "$PROJECT_DIR/tools/_mobile_checks.sh"
    check_server_url
    check_steam_appid
    for preset in "${PRESETS[@]}"; do
      check_bundle_id "$preset" 'application/bundle_identifier'  # empty on Windows and Linux
    done
    report_problems
  fi
fi

# On a clean checkout .godot/ does not exist yet: import resources and register the
# GodotSteam GDExtension first, otherwise the export misses them.
echo "==> Importing project"
"$GODOT" --headless --path "$PROJECT_DIR" --import

for preset in "${PRESETS[@]}"; do
  dir="$(out_dir "$preset")"
  if [[ -z "$dir" ]]; then
    echo "Unknown preset '$preset' (known: Windows Desktop, Linux, macOS)" >&2
    exit 1
  fi
  rm -rf "build/$dir"
  mkdir -p "build/$dir"
  out="$(sed -n "/^name=\"$preset\"$/,/^export_path=/p" export_presets.cfg | sed -n 's/^export_path="\(.*\)"$/\1/p')"
  echo "==> $preset -> $out"
  "$GODOT" --headless --path "$PROJECT_DIR" "$MODE" "$preset" "$out"
done

echo "Done. Builds are in $PROJECT_DIR/build/"
