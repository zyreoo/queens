#!/usr/bin/env bash
# Export the Queens Xcode project for iOS/iPadOS (macOS only). Setup: docs/MOBILE-BUILD.md.
#
#   tools/build_ios.sh            debug Xcode project    -> build/ios/Queens.xcodeproj
#   tools/build_ios.sh release    release Xcode project, then Product > Archive in Xcode
#   tools/build_ios.sh check      only report what is missing on this machine
#
# Signing happens in Xcode with the team set in the iOS preset (CONFIG.md).
# ALLOW_INSECURE=1 lets a release export use a ws:// server or placeholder ids.
set -euo pipefail
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$PROJECT_DIR/tools/_godot.sh"
source "$PROJECT_DIR/tools/_mobile_checks.sh"
cd "$PROJECT_DIR"
MODE="${1:-debug}"
case "$MODE" in debug|release|check) ;; *) echo "usage: build_ios.sh [debug|release|check]" >&2; exit 2 ;; esac

need_file "$TEMPLATES_DIR/ios.zip" "Godot $GODOT_VERSION export templates (Editor > Manage Export Templates)"
xcodebuild -version >/dev/null 2>&1 || problem "Xcode is missing or not selected (xcode-select -s /Applications/Xcode.app)"
if [[ "$MODE" == release ]]; then
  check_release_identity "iOS" 'application/bundle_identifier'
  [[ "$(preset_value iOS application/app_store_team_id)" != CHANGEME* ]] \
    || problem "application/app_store_team_id is still a placeholder (see CONFIG.md)"
fi
report_problems
[[ "$MODE" == check ]] && exit 0

mkdir -p build/ios
"$GODOT" --headless --path . --import
FLAG=--export-debug; [[ "$MODE" == release ]] && FLAG=--export-release
"$GODOT" --headless --path . "$FLAG" "iOS" build/ios/Queens.ipa
[[ -d build/ios/Queens.xcodeproj ]] || { echo "Export failed (see above)" >&2; exit 1; }
echo "Wrote build/ios/Queens.xcodeproj. Next: open it in Xcode, pick your device and Run"
echo "(release: Product > Archive > Distribute App)."
