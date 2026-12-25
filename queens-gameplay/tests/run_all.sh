#!/usr/bin/env bash
# Every headless check of the client. CI runs exactly this.
#
#   tests/run_all.sh offline                        everything that needs no server: logic,
#                                                   network, sound, the table in every state and
#                                                   screen size, the release export guard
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
	client lifecycle 60 lifecycle_test --server=ws://127.0.0.1:18556 &
	client privacy 60 privacy_test --server=ws://127.0.0.1:18558 &
	client quality 60 quality_test &
	client bgmotion 40 bg_motion_test &
	{ "$PROJECT/tests/export_guard_test.sh"; echo "exit $?"; } > "$LOG_DIR/exportguard.log" 2>&1 &

	# The table against a small server inside the test: every hand size and step.
	QUEENS_WINDOW=1920x1080 states 1080 18561 --size=1920x1080 &
	QUEENS_WINDOW=1280x800 states 800 18562 --size=1920x1200 &  # stretched to this logical size
	QUEENS_WINDOW=1688x780 QUEENS_DEVICE=phone QUEENS_POINT_SCALE=2 QUEENS_SAFE_AREA=47,0,47,21 QUEENS_QUALITY=mobile \
		states phone 18563 &

	# Targets, safe areas and overlaps on touch screens (tools/touch_audit.sh shows them).
	source "$PROJECT/tests/touch_sizes.sh"
	local port=18600 size
	for size in "${TOUCH_SIZES[@]}"; do
		port=$((port + 1))
		# shellcheck disable=SC2086
		touch_size $port $size &
	done
	wait  # all of them mostly sleep, so they can run at once
	client audio 40 audio_test  # alone: net_test is sensitive to load

	# 1 to 15 opponents, after the tests above: they need the processor more.
	local half n=0
	for half in 1,2,3,4,5,6,7 8,9,10,11,12,13,14,15; do
		n=$((n + 10))
		QUEENS_WINDOW=1920x1080 seats 1080 $half $((18700 + n)) --size=1920x1080 &
		QUEENS_WINDOW=1280x800 seats 800 $half $((18701 + n)) --size=1920x1200 &
		QUEENS_WINDOW=1688x780 QUEENS_DEVICE=phone QUEENS_POINT_SCALE=2 QUEENS_SAFE_AREA=47,0,47,21 QUEENS_QUALITY=mobile \
			seats phone $half $((18702 + n)) &
		QUEENS_WINDOW=1334x750 QUEENS_DEVICE=phone QUEENS_POINT_SCALE=2 QUEENS_SAFE_AREA=0,0,0,0 QUEENS_QUALITY=mobile \
			seats se $half $((18703 + n)) &
		QUEENS_WINDOW=1024x768 QUEENS_DEVICE=tablet QUEENS_POINT_SCALE=1 QUEENS_SAFE_AREA=0,20,0,20 QUEENS_QUALITY=mobile \
			seats tablet $half $((18704 + n)) &
	done
	wait

	for t in logic net audio credits lifecycle privacy quality exportguard states-1080 states-800 states-phone; do
		verdict "$t" "checks, 0 failed"
	done
	for t in 1080 800 phone se tablet; do
		for half in 1 8; do verdict "seats-$t-$half" "checks, 0 failed"; done
	done
	verdict bgmotion "BG_MOTION PASS"
	for size in "${TOUCH_SIZES[@]}"; do verdict "touch-${size%% *}" "checks, 0 failed"; done
}

# states <name> <port> [args]
states() {
	local name="$1" port="$2"
	shift 2
	QUEENS_GAME_SPEED=4 client "states-$name" 150 table_states_test --server="ws://127.0.0.1:$port" --port="$port" "$@"
}

# seats <name> <counts> <port> [args]: the log is named after the first count
seats() {
	local name="seats-$1-${2%%,*}" only="$2" port="$3"
	shift 3
	QUEENS_GAME_SPEED=4 client "$name" 240 seats_test --server="ws://127.0.0.1:$port" --port="$port" --only="$only" "$@"
}

# touch_size <port> <a line of TOUCH_SIZES>
touch_size() {
	rm -rf "$LOG_DIR/home/touch-$2"  # the first-launch offer shows once per user folder
	QUEENS_DEVICE="$3" QUEENS_WINDOW="$((${4%x*} * $5))x$((${4#*x} * $5))" QUEENS_POINT_SCALE="$5" QUEENS_SAFE_AREA="$6" QUEENS_QUALITY=mobile \
		client "touch-$2" 200 touch_audit --first-launch=1 --name=Alice --server="ws://127.0.0.1:$1" --port="$1"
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

	client table 60 table_test --server="$SERVER" --name=Tester & pids+=($!)
	python3 "$PROJECT/tools/protocol_smoke.py" "$SERVER/ws" > "$LOG_DIR/smoke.log" 2>&1 \
		&& echo "exit 0" >> "$LOG_DIR/smoke.log" || echo "exit 1" >> "$LOG_DIR/smoke.log" & pids+=($!)
	client bots 180 table_bot $bot --bot=host --room=bots --name=Solo --players=4 --ai=3 & pids+=($!)
	# The lobby test waits at a Quick Play table too: one after the other, or they meet.
	{
		client lobby 60 lobby_test --server="$SERVER" --name=Tester
		# Two people at one table: a whole game, then the lobby without a host.
		client quick1 180 table_bot $bot --bot=host --quick=1 --name=Quick --rematch=first &
		client quick2 180 table_bot $bot --bot=guest --quick=1 --name=Quack --rematch=second &
		wait
	} & pids+=($!)
	client pad 100 pad_test --server="$SERVER" --name=Tester & pids+=($!)
	rm -rf "$LOG_DIR/home/howto"   # the first-launch offer shows once per user folder
	client howto 150 howto_test --server="$SERVER" --name=Tester --first-launch=1 & pids+=($!)
	client two1 180 table_bot $bot --bot=host --room=two --name=Host --players=2 & pids+=($!)
	client two2 180 table_bot $bot --bot=guest --room=two --name=Guest & pids+=($!)
	client auto1 180 autoplay --server="$SERVER" --autoplay=host --room=auto --name=Host --players=2 & pids+=($!)
	client auto2 180 autoplay --server="$SERVER" --autoplay=guest --room=auto --name=Guest & pids+=($!)
	# The Queen variants: three people play until somebody used the Queen, then to the end.
	bot="--server=$SERVER --act-delay=0.15"
	client draw2a 180 table_bot $bot --until=queen_pick --bot=host --room=draw2 --name=Ana --players=3 \
		--options='{"queen_mode":"draw2","target_score":100}' & pids+=($!)
	client draw2b 180 table_bot $bot --until=queen_pick --bot=guest --room=draw2 --name=Bob & pids+=($!)
	client draw2c 180 table_bot $bot --until=queen_pick --bot=guest --room=draw2 --name=Cleo & pids+=($!)
	client swap2a 180 table_bot $bot --until=queen_swap --bot=host --room=swap2 --name=Ana --players=3 \
		--options='{"queen_mode":"double_swap"}' & pids+=($!)
	client swap2b 180 table_bot $bot --until=queen_swap --bot=guest --room=swap2 --name=Bob & pids+=($!)
	client swap2c 180 table_bot $bot --until=queen_swap --bot=guest --room=swap2 --name=Cleo & pids+=($!)
	rm -rf "$LOG_DIR/home/privacyroom"  # it refuses to erase settings it did not write
	client privacyroom 60 privacy_room_test --server="$SERVER" & pids+=($!)
	wait "${pids[@]}"

	for t in lobby table pad howto privacyroom; do verdict "$t" "checks, 0 failed"; done
	verdict smoke "."
	for t in bots two1 two2 auto1 auto2 draw2a draw2b draw2c swap2a swap2b swap2c; do verdict "$t" "RESULT"; done
	for t in quick1 quick2; do verdict "$t" "REMATCH ok"; done
}

# Imports the assets and registers the scripts; the first run of a fresh clone needs it.
env HOME="$LOG_DIR/home" "$GODOT" --headless --path "$PROJECT" --import > "$LOG_DIR/import.log" 2>&1

case "$MODE" in
	offline | online) "$MODE" ;;
	*) echo "usage: $0 offline|online"; exit 2 ;;
esac
echo "logs: $LOG_DIR"
exit "$FAILED"
