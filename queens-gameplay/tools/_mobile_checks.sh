# Sourced by build_android.sh / build_ios.sh after _godot.sh: collects every missing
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
check_release_identity() {
  [[ "${ALLOW_INSECURE:-0}" == 1 ]] && return 0
  local id="$(preset_value "$1" "$2")"
  [[ "$id" != *CHANGEME* ]] || problem "$2 is still the placeholder $id (see CONFIG.md)"
  local url="$(sed -n 's|^config/server_url.release="\(.*\)"$|\1|p' project.godot)"
  [[ "$url" == wss://* && "$url" != *REPLACE-ME* ]] \
    || problem "config/server_url.release is '$url'; set your production wss:// URL (see CONFIG.md)"
  local privacy="$(sed -n 's|^config/privacy_url="\(.*\)"$|\1|p' project.godot)"
  [[ "$privacy" == https://* && "$privacy" != *REPLACE-ME* ]] \
    || problem "config/privacy_url is '$privacy'; both stores require a public privacy policy (see CONFIG.md)"
}
