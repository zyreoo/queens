#!/usr/bin/env bash
# Build Queens for Android. Setup: docs/MOBILE-BUILD.md. Identity and keys: CONFIG.md.
#
#   tools/build_android.sh            debug APK    -> build/android/Queens-debug.apk
#   tools/build_android.sh release    release AAB  -> build/android/Queens.aab  (Play Console)
#   tools/build_android.sh check      only report what is missing on this machine
#
# Release signing comes from the environment, never from the repo:
#   GODOT_ANDROID_KEYSTORE_RELEASE_PATH / _USER / _PASSWORD
# ALLOW_INSECURE=1 lets a release build use a ws:// server or placeholder ids (local testing).
set -euo pipefail
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$PROJECT_DIR/tools/_godot.sh"
source "$PROJECT_DIR/tools/_mobile_checks.sh"
cd "$PROJECT_DIR"
MODE="${1:-debug}"
case "$MODE" in debug|release|check) ;; *) echo "usage: build_android.sh [debug|release|check]" >&2; exit 2 ;; esac

need_file "$TEMPLATES_DIR/android_debug.apk" "Godot $GODOT_VERSION export templates (Editor > Manage Export Templates)"
if [[ "$MODE" != debug ]]; then
  need_file "$TEMPLATES_DIR/android_source.zip" "Godot $GODOT_VERSION export templates (Gradle source, needed for the AAB)"
fi
JAVA="$(editor_setting export/android/java_sdk_path)"
SDK="$(editor_setting export/android/android_sdk_path)"
if [[ ! -x "$JAVA/bin/java" ]]; then
  problem "Editor Settings > Export > Android > Java SDK Path is not set to a JDK 17+ (suggestion: $(/usr/libexec/java_home 2>/dev/null || echo 'install a JDK 17'))"
fi
if [[ ! -d "$SDK/platform-tools" ]]; then
  problem "Editor Settings > Export > Android > Android SDK Path is not set (suggestion: $HOME/Library/Android/sdk)"
fi
if [[ "$MODE" == release ]]; then
  check_release_identity "Android Play Store" 'package/unique_name'
  for v in PATH USER PASSWORD; do
    name="GODOT_ANDROID_KEYSTORE_RELEASE_$v"
    [[ -n "${!name:-}" ]] || problem "$name is not set (see CONFIG.md)"
  done
fi
report_problems
[[ "$MODE" == check ]] && exit 0

mkdir -p build/android
"$GODOT" --headless --path . --import
if [[ "$MODE" == debug ]]; then
  OUT=build/android/Queens-debug.apk
  rm -f "$OUT"
  "$GODOT" --headless --path . --export-debug "Android" "$OUT"
  [[ -f "$OUT" ]] || { echo "Export failed (see above)" >&2; exit 1; }
  echo "Wrote $OUT. Install it with: adb install -r $PROJECT_DIR/$OUT"
else
  OUT=build/android/Queens.aab
  rm -f "$OUT"
  INSTALL=()
  [[ -d android/build ]] || INSTALL=(--install-android-build-template)
  "$GODOT" --headless --path . ${INSTALL[@]+"${INSTALL[@]}"} --export-release "Android Play Store" "$OUT"
  [[ -f "$OUT" ]] || { echo "Export failed (see above)" >&2; exit 1; }
  echo "Wrote $OUT. Upload it to Play Console > Testing > Internal testing."
fi
