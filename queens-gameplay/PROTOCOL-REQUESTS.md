# Protocol requests from the Godot client

The client implements `queens-server-go/PROTOCOL.md` (protocol version 1) as
written. All wire names live in `scripts/protocol.gd`.

`tools/protocol_smoke.py` replays the client's exact messages against a running
server and plays full games for 2, 3 and 4 players: create, list, join, ready,
initial selection, turns, King reveal, mid-game disconnect and rejoin, QUEENS,
result and rematch. It passes against `queens-server-go` at commit `f174c7c`.

Nothing is blocking. These would improve the client. Forward them to the server
session if you agree.

## Nice to have

1. **Reconnect deadline per player.** `room.players[]` could include
   `disconnected_until` (unix seconds), or `hello` could include
   `reconnect_grace_seconds`. The table could then show "Bob has 1:45 to come
   back" instead of just "disconnected".
2. **Push room-list updates.** Right now the menu sends `list_rooms` every 4 s
   while it is open. That is well under the rate limit, but a `room_list` push to
   connections that are in no room would make the list live and save traffic.
3. **`request_id` on `state` for the request that caused it.** The client matches
   errors to requests through `request_id`. Success comes back as a plain
   `state`, so the client clears its "waiting for server" marker on any `state`.
   That works, but an echoed `request_id` would make it exact.
4. **Ready flag after a finished game.** RULES.md says ready flags reset when a
   game *starts*. After a game ends, everyone shows "not ready" until they press
   *Play again*, which is what the client expects. Please keep this behaviour
   stable or document a change.

## Client-side assumptions (please keep stable)

- Server `hello` is always the first message. The client sends nothing before
  it. If a session token is stored for the same server URL, `rejoin` is the
  first request.
- `state.version` only grows within a room. It resets for the client after
  `joined`.
- `left` means the client forgets the session token.
- `invalid_session_token` sends the client back to the menu.
- `game` stays as the finished game, with `result`, until the next game starts.
  The result screen depends on this.
