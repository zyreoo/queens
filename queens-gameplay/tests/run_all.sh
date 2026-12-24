#!/usr/bin/env bash
# Every headless check of the client. CI runs exactly this.
#
#   tests/run_all.sh offline                        load, logic, network, sound: no server needed
#   SERVER_BIN=path/to/queens-server tests/run_all.sh online
#                                                   the screens and whole games against a real
#                                                   server, started here on a free port
#
# GODOT is the engine (default: `godot`). Logs are kept in LOG_DIR (default: a
# new temporary folder). A test fails when it exits with an error, takes too
# long, prints a script error (Godot itself exits 0 after one) or never prints
# its result line.
set -u
MODE="${1:-}"
GODOT="${GODOT:-godot}"
PROJECT="$(cd "$(dirname "$0")/.." && pwd)"
LOG_DIR="${LOG_DIR:-$(mktemp -d "${TMPDIR:-/tmp}/queens-tests.XXXXXX")}"
mkdir -p "$LOG_DIR"
LOG_DIR="$(cd "$LOG_DIR" && pwd)"
SERVER_PID=""
trap '[ -n "$SERVER_PID" ] && kill "$SERVER_PID" 2>/dev/null' EXIT

# client <log name> <seconds> <script> [args]: one Godot process with its own user://
client() {
	local name="$1" limit="$2" script="$3"
	shift 3
	mkdir -p "$LOG_DIR/home/$name"
	env HOME="$LOG_DIR/home/$name" XDG_DATA_HOME="$LOG_DIR/home/$name" XDG_CONFIG_HOME="$LOG_DIR/home/$name" \
		perl -e 'alarm shift; exec @ARGV or die "cannot start $ARGV[0]: $!\n"' "$limit" \
		"$GODOT" --headless --path "$PROJECT" -s "res://tests/$script.gd" -- --profile="$name" "$@" \
		> "$LOG_DIR/$name.log" 2>&1
	echo "exit $?" >> "$LOG_DIR/$name.log"
}

# verdict <log name> <pattern the log must contain>
FAILED=0
verdict() {
	local log="$LOG_DIR/$1.log"
	if [ "$(tail -n 1 "$log")" = "exit 0" ] && grep -qE "$2" "$log" && ! grep -qE "SCRIPT ERROR|Parse Error" "$log"; then
		echo "ok    $1  $(grep -E "$2" "$log" | tail -n 1 | cut -c1-110)"
	else
		FAILED=1
		echo "FAIL  $1 ($(tail -n 1 "$log"))"
		{ grep -A3 -E "FAIL:|SCRIPT ERROR|Parse Error|SERVER ERROR|TIMEOUT" "$log" | head -n 40
			echo "... last lines:"
			tail -n 15 "$log"; } | sed 's/^/      /'
	fi
}

offline() {
	client load 40 load_test
	verdict load "checks, 0 failed"
	[ "$FAILED" = 0 ] || return  # nothing else can work
	client logic 50 logic_test &
	client net 50 net_test &
	client credits 50 credits_test &
	wait
	client audio 40 audio_test  # alone: net_test is sensitive to load
	verdict logic "checks, 0 failed"
	verdict net "checks, 0 failed"
	verdict audio "checks, 0 failed"
	verdict credits "checks, 0 failed"
}

start_server() {
	local port
	port="$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')"
	# Every client here has the same address, so lift the per-address room limit.
	# On exit do not wait minutes for a game that a test left running.
	PORT="$port" MAX_ROOMS_PER_IP=500 DRAIN_TIMEOUT=1s "$SERVER_BIN" > "$LOG_DIR/server.log" 2>&1 &
	SERVER_PID=$!
	SERVER="ws://127.0.0.1:$port"
	for _ in $(seq 50); do
		curl -fs "http://127.0.0.1:$port/health" > /dev/null && return 0
		sleep 0.2
	done
	echo "FAIL  the server did not start"
	# CI logs are public, the server is not.
	[ -n "${CI:-}" ] || cat "$LOG_DIR/server.log"
	return 1
}

online() {
	[ -x "${SERVER_BIN:-}" ] || { echo "SERVER_BIN must be the queens-server program"; exit 2; }
	start_server || exit 1
	local pids=() bot="--server=$SERVER --act-delay=0.3 --queens-after=4"
	export QUEENS_GAME_SPEED=4

	client lobby 60 lobby_test --server="$SERVER" --name=Tester & pids+=($!)
	client table 60 table_test --server="$SERVER" --name=Tester & pids+=($!)
	python3 "$PROJECT/tools/protocol_smoke.py" "$SERVER/ws" > "$LOG_DIR/smoke.log" 2>&1 \
		&& echo "exit 0" >> "$LOG_DIR/smoke.log" || echo "exit 1" >> "$LOG_DIR/smoke.log" & pids+=($!)
	client bots 180 table_bot $bot --bot=host --room=bots --name=Solo --players=4 --ai=3 & pids+=($!)
	client quick 180 table_bot $bot --bot=host --quick=1 --name=Quick & pids+=($!)
	client pad 100 pad_test --server="$SERVER" --name=Tester & pids+=($!)
	rm -rf "$LOG_DIR/home/howto"   # the first-launch offer shows once per user folder
	client howto 150 howto_test --server="$SERVER" --name=Tester --first-launch=1 & pids+=($!)
	client two1 180 table_bot $bot --bot=host --room=two --name=Host --players=2 & pids+=($!)
	client two2 180 table_bot $bot --bot=guest --room=two --name=Guest & pids+=($!)
	client auto1 180 autoplay --server="$SERVER" --autoplay=host --room=auto --name=Host --players=2 & pids+=($!)
	client auto2 180 autoplay --server="$SERVER" --autoplay=guest --room=auto --name=Guest & pids+=($!)
	wait "${pids[@]}"

	for t in lobby table pad howto; do verdict "$t" "checks, 0 failed"; done
	verdict smoke "."
	for t in bots quick two1 two2 auto1 auto2; do verdict "$t" "RESULT"; done
}

# Imports the assets and registers the scripts; the first run of a fresh clone needs it.
env HOME="$LOG_DIR/home" "$GODOT" --headless --path "$PROJECT" --import > "$LOG_DIR/import.log" 2>&1

case "$MODE" in
	offline | online) "$MODE" ;;
	*) echo "usage: $0 offline|online"; exit 2 ;;
esac
echo "logs: $LOG_DIR"
exit "$FAILED"
