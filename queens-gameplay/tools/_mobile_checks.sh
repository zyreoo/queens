# Sourced by build_android.sh / build_ios.sh after _godot.sh, and by export_all.sh: collects every missing
# prerequisite first, so one run tells you the whole list.
PROBLEMS=()
problem() { PROBLEMS+=("$1"); }
need_file() { [[ -e "$1" ]] || problem "missing $1: $2"; }

report_problems() {
  if [[ ${#PROBLEMS[@]} -eq 0 ]]; then echo "All prerequisites found."; return 0; fi
  echo "Cannot build yet:" >&2
  for p in "${PROBLEMS[@]}"; do echo "  - $p" >&2; done
  exit 1
}

# editor_setting <key>: string value from Godot's editor settings ("" when unset)
editor_setting() {
  local file="$(dirname "$(dirname "$TEMPLATES_DIR")")/editor_settings-$(echo "$GODOT_VERSION" | cut -d. -f1,2).tres"
  [[ "$(uname -s)" == Darwin ]] || file="${XDG_CONFIG_HOME:-$HOME/.config}/godot/$(basename "$file")"
  [[ -f "$file" ]] && sed -n "s|^$1 = \"\(.*\)\"\$|\1|p" "$file" | head -1 || true
}

# preset_value <preset name> <option>
preset_value() {
  awk -v n="name=\"$1\"" -v k="$2=" '
    /^\[preset\.[0-9]+\]$/ { on = 0 }
    $0 == n { on = 1 }
    on && index($0, k) == 1 { v = substr($0, length(k) + 1); gsub(/^"|"$/, "", v); print v; exit }
  ' export_presets.cfg
}

# Release builds must not ship placeholders or an unencrypted server URL.
# ALLOW_INSECURE=1 skips the checks for a local test build.

# check_bundle_id <preset name> <option>
check_bundle_id() {
  local id="$(preset_value "$1" "$2")"
  [[ "$id" != *CHANGEME* ]] || problem "$2 is still the placeholder $id (see CONFIG.md)"
}

check_server_url() {
  local url="$(sed -n 's|^config/server_url.release="\(.*\)"$|\1|p' project.godot)"
  [[ "$url" == wss://?* && "$url" != *REPLACE-ME* ]] \
    || problem "config/server_url.release is '$url'; set your production wss:// URL (see CONFIG.md)"
}

# The id Steam gives a game; 480 is Valve's public test app (Spacewar).
check_steam_appid() {
  local id="$(tr -d '[:space:]' < steam_appid.txt 2>/dev/null || true)"
  [[ "$id" =~ ^[0-9]+$ && "$id" != 480 ]] \
    || problem "steam_appid.txt is '$id'; set the Steam App ID of Queens (see STEAM.md)"
}

# check_release_identity <preset name> <option>: everything a store build needs
check_release_identity() {
  [[ "${ALLOW_INSECURE:-0}" == 1 ]] && return 0
  check_bundle_id "$1" "$2"
  check_server_url
  local privacy="$(sed -n 's|^config/privacy_url="\(.*\)"$|\1|p' project.godot)"
  [[ "$privacy" == https://* && "$privacy" != *REPLACE-ME* ]] \
    || problem "config/privacy_url is '$privacy'; both stores require a public privacy policy (see CONFIG.md)"
}
