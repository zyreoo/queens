# Protocol requests from the Godot client

The client implements `queens-server-go/PROTOCOL.md` (protocol version 3) as
written. All wire names live in `scripts/protocol.gd`.

`tools/protocol_smoke.py` replays the client's exact messages against a running
server and plays full games for 2, 3 and 4 players: create, list, join, ready,
initial selection, draw, discard or swap, King peek, Jack swap, mid-game
disconnect and rejoin, QUEENS final round, result and rematch. It passes
against `queens-server-go` at commit `fe53dd3`. `tests/autoplay.gd` plays the
same flow through the real Godot screens.

## Done in protocol v2 (thanks)

All four requests from v1 are in: `disconnected_until` and
`reconnect_grace_seconds` (the table shows a countdown), pushed `room_list`
(the menu no longer polls), `request_id` echoed on `state`, and ready flags
stay reset after a game.

## Open requests

1. **`request_id` on `rate_limited`** when the message can be parsed. Without it
   the client cannot tell which request was refused.
5. **`away` / `back` (mobile).** When a phone goes to the background, the OS may
   keep the socket open for a while, so the others see a player who looks
   connected but never moves. A message sent on `APPLICATION_PAUSED`
   (`{"type":"away","away":true}`, and `false` on return) would let the server
   mark the player at once and shorten the wait. Until then the client only
   pauses its own heartbeat and rejoins on return; the turn timer and the
   reconnect grace cover the rest. `app_lifecycle.gd` is where it would be sent.

## Not used by the client yet

- `queen_mode` other than `classic` (steps `queen_pick`, `queen_swap`) and
  `target_score`: the lobby does not offer them, because the table has no
  controls for those steps and no place for match totals.
- `lock_caller_hand` and `caller_lowest_scores_zero`: not offered in the lobby.
- `DELETE /account` and `hello_ok.stats`.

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
- A turn intent that succeeds always changes `game.step`, `game.turn_player_id`
  or `game.phase`. The client clears its "waiting for the server" marker on
  that change (or on an `error`).
