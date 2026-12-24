#!/usr/bin/env bash
# tools/export_all.sh must refuse a release build that still has placeholders.
# Works on a small temporary copy of the project with a stand-in for Godot, so
# it exports nothing and does not depend on what project.godot says today.
set -u
SOURCE="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/queens-guard.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
CHECKS=0
FAILURES=0

cat > "$WORK/godot" <<'STUB'
#!/usr/bin/env bash
[ "$1" = --version ] && { echo 4.8.stable; exit 0; }
echo "$*" >> "$(dirname "$0")/calls"
STUB
chmod +x "$WORK/godot"

# project <server url> <steam app id> <bundle id>
project() {
	rm -rf "$WORK/p" "$WORK/calls"
	mkdir -p "$WORK/p/build/macos" "$WORK/p/build/windows"
	cp -R "$SOURCE/tools" "$WORK/p/tools"
	touch "$WORK/p/build/macos/last-good-build" "$WORK/p/build/windows/last-good-build"
	sed "s|^config/server_url.release=.*|config/server_url.release=\"$1\"|; s|^config/privacy_url=.*|config/privacy_url=\"https://REPLACE-ME.example/privacy\"|" \
		"$SOURCE/project.godot" > "$WORK/p/project.godot"
	sed "s|^\(application/bundle_identifier\)=.*|\1=\"$3\"|" "$SOURCE/export_presets.cfg" > "$WORK/p/export_presets.cfg"
	[ -z "$2" ] || printf '%s\n' "$2" > "$WORK/p/steam_appid.txt"
}

check() {
	CHECKS=$((CHECKS + 1))
	eval "$2" && return
	FAILURES=$((FAILURES + 1))
	echo "[guard] FAIL: $1"
	sed 's/^/        /' "$WORK/out"
}

# export_all [VAR=value ...] [-- preset ...]
export_all() {
	local vars=()
	while [ $# -gt 0 ] && [ "$1" != -- ]; do vars+=("$1"); shift; done
	[ $# -gt 0 ] && shift
	rm -f "$WORK/calls"
	env -u DEBUG -u ALLOW_INSECURE GODOT="$WORK/godot" ${vars[@]+"${vars[@]}"} "$WORK/p/tools/export_all.sh" "$@" > "$WORK/out" 2>&1
	STATUS=$?
}

# refused <what> <text the message must have>
refused() {
	check "$1: refused" '[ "$STATUS" != 0 ]'
	check "$1: says why ($2)" 'grep -qF -- "'"$2"'" "$WORK/out"'
	check "$1: Godot was not started" '[ ! -e "$WORK/calls" ]'
	check "$1: the last build is still there" '[ -e "$WORK/p/build/macos/last-good-build" ] && [ -e "$WORK/p/build/windows/last-good-build" ]'
}

# exported <what> <how many presets>
exported() {
	check "$1: accepted" '[ "$STATUS" = 0 ]'
	check "$1: $2 exports" '[ "$(grep -c -- "--export-" "$WORK/calls")" = '"$2"' ]'
}

URL=wss://play.queens.test/ws
ID=com.queens.game

project "$URL" 1234560 "$ID"; export_all
exported "a finished configuration" 3
check "as release builds" '[ "$(grep -c -- "--export-release" "$WORK/calls")" = 3 ]'

project wss://REPLACE-ME.example/ws 1234560 "$ID"; export_all; refused "placeholder server" "server_url.release"
project ws://play.queens.test/ws 1234560 "$ID"; export_all; refused "unencrypted server" "server_url.release"
project "" 1234560 "$ID"; export_all; refused "no server" "server_url.release"
project "wss://" 1234560 "$ID"; export_all; refused "a server without a name" "server_url.release"
project "$URL" 480 "$ID"; export_all; refused "Steam's test app" "steam_appid.txt"
printf '480\r\n' > "$WORK/p/steam_appid.txt"; export_all; refused "Steam's test app, Windows line end" "steam_appid.txt"
printf '480' > "$WORK/p/steam_appid.txt"; export_all; refused "Steam's test app, no line end" "steam_appid.txt"
project "$URL" "" "$ID"; export_all; refused "no Steam app id" "steam_appid.txt"
project "$URL" 1234560 com.CHANGEME.queens; export_all; refused "placeholder bundle id" "com.CHANGEME.queens"

project wss://REPLACE-ME.example/ws 480 com.CHANGEME.queens; export_all
for text in server_url.release steam_appid.txt com.CHANGEME.queens; do refused "all three at once" "$text"; done
export_all -- Linux; refused "one preset" "server_url.release"
check "Linux has no bundle id to complain about" '! grep -q CHANGEME "$WORK/out"'
export_all ALLOW_INSECURE=1 -- macOS
exported "ALLOW_INSECURE=1" 1
check "and it warns" 'grep -qi "do not publish" "$WORK/out"'
export_all DEBUG=1 -- macOS
exported "DEBUG=1" 1
check "as a debug build" 'grep -q -- "--export-debug" "$WORK/calls"'

echo "[guard] $CHECKS checks, $FAILURES failed"
[ "$FAILURES" = 0 ]
