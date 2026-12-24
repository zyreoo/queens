#!/usr/bin/env bash
# Runs tests/touch_audit.gd at every screen size we support, all at once.
#   tools/touch_audit.sh [screenshot folder]
# Sizes are in points (iOS) / dp (Android), drawn at the given pixels per point.
set -uo pipefail
cd "$(dirname "$0")/.."
source tools/_godot.sh
shots="${1:-}"

#      name          device  points      scale safe area (l,t,r,b in pt)
sizes=(
	"iphone-844x390   phone   844x390     2     47,0,47,21"
	"android-800x360  phone   800x360     2     28,0,0,0"
	"iphone-se-667x375 phone  667x375     2     0,0,0,0"
	"tablet-1024x768  tablet  1024x768    1     0,20,0,20"
	"tablet-1280x800  tablet  1280x800    1     0,0,0,0"
)

run_one() {
	local name=$1 device=$2 points=$3 scale=$4 safe=$5 port=$6
	local px="$((${points%x*} * scale))x$((${points#*x} * scale))"
	local log; log="$(mktemp)"
	# Its own user:// folder: the settings on this computer must not change the result.
	local home; home="$(mktemp -d)"; mkdir -p "$home/Library/Application Support"
	local extra=()
	[ -n "$shots" ] && extra=(--shots=1)
	HOME="$home" QUEENS_DEVICE=$device QUEENS_POINT_SCALE=$scale QUEENS_WINDOW=$px QUEENS_SAFE_AREA=$safe \
	QUEENS_QUALITY=mobile QUEENS_SHOT_DIR="${shots:-/dev/null}/$name" \
		"$GODOT" --path . --windowed -s res://tests/touch_audit.gd -- \
		--profile="audit-$name" --first-launch=1 --name=Alice --server="ws://127.0.0.1:$port" --port="$port" ${extra[@]+"${extra[@]}"} >"$log" 2>&1
	local code=$?
	echo "== $name: exit $code"
	grep -E '^\[audit\]|^SCRIPT ERROR|^          at: .*(scripts|tests)/' "$log" | sort | uniq -c | sort -rn | head -"${AUDIT_LINES:-40}"
	rm -rf "$log" "$home"
	return $code
}

fail=0
port=18600
pids=()
for s in "${sizes[@]}"; do
	port=$((port + 1))
	# shellcheck disable=SC2086
	run_one $s $port & pids+=($!)
done
for p in "${pids[@]}"; do wait "$p" || fail=1; done
exit $fail
