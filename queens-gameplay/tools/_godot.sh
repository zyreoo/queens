# Sourced by the build scripts: sets GODOT, GODOT_VERSION and TEMPLATES_DIR.
if [[ -z "${GODOT:-}" ]]; then
  for candidate in "$(command -v godot || true)" \
      "/Applications/Godot.app/Contents/MacOS/Godot" \
      "$HOME/Downloads/Godot.app/Contents/MacOS/Godot"; do
    if [[ -n "$candidate" && -x "$candidate" ]]; then GODOT="$candidate"; break; fi
  done
fi
if [[ -z "${GODOT:-}" || ! -x "$GODOT" ]]; then
  echo "Godot not found. Install Godot 4.8 or set GODOT=/path/to/godot." >&2
  exit 1
fi
# "4.8.stable.official.6b1d9928d" -> "4.8.stable" (the export template folder name)
GODOT_VERSION="$("$GODOT" --version 2>/dev/null | sed -E 's/\.(official|custom_build|gentoo|arch_linux).*//')"
case "$(uname -s)" in
  Darwin) TEMPLATES_DIR="$HOME/Library/Application Support/Godot/export_templates/$GODOT_VERSION" ;;
  *) TEMPLATES_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/$GODOT_VERSION" ;;
esac
