#!/usr/bin/env bash
# Take the 1920x1080 store screenshots: a real four-player game on a server
# started here, with three headless clients and one visible window.
#
#   GODOT=... SERVER_BIN=path/to/queens-server tools/store_shots.sh OUT_DIR
#
# Takes about three minutes, most of it one real game. OUT_DIR gets every picture; choose by eye and copy the
# good ones to docs/store/screenshots/ (names there: see docs/store/ASSETS.md).
# Run it again after anything visible changes. Needs python3 with `websockets`
# for the rooms on the menu's list. Leave the window in front while it runs.
set -euo pipefail
cd "$(dirname "$0")/.."
source tools/_godot.sh
[ $# -eq 1 ] && [ -x "${SERVER_BIN:-}" ] || { sed -n 2,13p "$0"; exit 2; }
mkdir -p "$1"; OUT="$(cd "$1" && pwd)"
TMP="$(mktemp -d)"
PIDS=()
trap 'kill "${PIDS[@]}" 2>/dev/null; wait 2>/dev/null; rm -rf "$TMP"' EXIT

# A free port of its own; never 8080.
PORT="$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')"
PORT="$PORT" DRAIN_TIMEOUT=1s "$SERVER_BIN" > "$OUT/server.log" 2>&1 & PIDS+=($!)
SERVER="ws://127.0.0.1:$PORT"
for _ in $(seq 50); do curl -fs "http://127.0.0.1:$PORT/health" > /dev/null && break; sleep 0.1; done

python3 - "$SERVER/ws" <<'PY' & PIDS+=($!)
import asyncio, json, sys, websockets
ROOMS = [("Sunday table", ["Marta", "Felix"], 4), ("Snap school", ["Ondrej"], 3),
         ("Cards & coffee", ["Leila", "Jonas", "Pia"], 4), ("Two of us", ["Hugo"], 2)]
async def main():
    keep = []
    for room, people, size in ROOMS:
        code = ""
        for i, name in enumerate(people):
            ws = await websockets.connect(sys.argv[1])
            keep.append(ws)
            await ws.recv()
            msg = ({"type": "create_room", "player_name": name, "room_name": room, "public": True, "max_players": size}
                   if i == 0 else {"type": "join_room", "player_name": name, "code": code})
            await ws.send(json.dumps(dict(msg, request_id="r")))
            while not code or i:
                got = json.loads(await ws.recv())
                if got["type"] == "error":
                    print("room list:", got, file=sys.stderr)
                    break
                if got["type"] == "joined":
                    code = got.get("room_code") or got.get("code") or code
                    break
    await asyncio.sleep(600)
asyncio.run(main())
PY

run() { # run <profile> <args>: one client with its own user://
	mkdir -p "$TMP/$1/Library/Application Support"
	HOME="$TMP/$1" XDG_DATA_HOME="$TMP/$1" "$GODOT" --path . "${@:2}" --profile="$1" --server="$SERVER" > "$OUT/$1.log" 2>&1
}
for guest in Mira Tobias Ines; do
	run "$guest" --headless -s res://tests/table_bot.gd -- --bot=guest --room="Friday night" --name="$guest" --act-delay="${DELAY:-1.0}" & PIDS+=($!)
done
QUEENS_WINDOW=1920x1080 run host -s res://tools/store_shots.gd -- --bot=host --room="Friday night" \
	--name=Alex --players=4 --act-delay="${DELAY:-1.0}" --out="$OUT"
grep "^\[bot" "$OUT/host.log" | tail -n 3
