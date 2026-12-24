# UI hooks: what the game logic exposes to the visual layer

The client is split in two:

- **Logic** (network, protocol, game state, and which input is allowed when):
  `scripts/network.gd`, `scripts/protocol.gd`, `scripts/game_state.gd`, and the
  input/intent parts of `scripts/screens/*.gd`.
- **Visuals** (look, layout, animation, sound): `scripts/card.gd` + `scenes/card.tscn`,
  `scripts/effects.gd`, `scripts/ui/ui.gd`, themes, shaders, fonts, and the
  `_build()` / layout code of the screens.

The visual layer only **listens** to the signals below and **reads** state. It
never sends messages to the server and never changes `GameState`. Everything
on screen must still be renderable from `GameState.game` alone (a rejoin
replays no events), so treat these signals as triggers for animation, not as
the source of truth.

Protocol: `queens-server-go/PROTOCOL.md` version 3 (version 2 servers still work). All wire names live in
`scripts/protocol.gd`; read fields through its accessors
(`Protocol.card_rank(card)`, `Protocol.action_type(a)`, …), not by key.

## Autoload `GameState` (`scripts/game_state.gd`)

### State you can read

| Member | Meaning |
|---|---|
| `player_id` | Me. |
| `room`, `game` | The last `state.room` / `state.game` from the server (`{}` if none). |
| `version` | `state.version` of that snapshot. |
| `players()` | `room.players` in seat order. |
| `player_name(id)`, `player_info(id)` | Name / room entry of a player. |
| `phase()` | `selecting`, `playing`, `finished` or `""`. |
| `step()` | While playing: `draw`, `decide`, `king_peek`, `jack_swap`. |
| `is_my_turn()`, `my_step_is(step)` | Turn helpers. |
| `turn_seconds_left()` | Seconds until the server moves for whoever must act; `-1` when no timer runs. |
| `server_now_msec()` | The server's clock in Unix ms. Use it for every deadline, never the PC clock. |
| `is_queued()`, `queue_seconds_left()` | Waiting at a Quick Play table / longest remaining wait. `leave_room()` cancels it. |
| `snap_open()` | A card just landed in the centre and I may throw in one of the same rank. Closes by itself, without a state. |
| `am_auto()`, `resume()` | The server plays my seat (two missed turns) / take it back. |
| `seat_order()`, `opponents()` | Player ids in turn order; opponents start after me. |
| `hand_of(id)` | That player's `hands[]` entry (`cards` in hand order). |
| `peeked_face(card_id)` | The face I peeked at (initial selection or King) for the next 4 s, else `{}`. |

### Signals

| Signal | When | Typical animation |
|---|---|---|
| `room_changed` | Every new `state` (and on leaving). | Re-render. |
| `game_changed` | Every new `state` (and on leaving). | Re-render. |
| `phase_changed(phase)` | `game.phase` changed (`selecting`, `playing`, `finished`, `""`). | Deal / reveal-all banner. |
| `turn_changed(player_id)` | Whose turn it is changed (also on the first turn). | Move the turn marker, "your turn" sting. |
| `step_changed(step)` | The step or the turn changed while playing. | Show the right prompt. |
| `action_applied(action)` | A new `game.last_action` arrived. **Not** emitted for the first snapshot after a (re)join. | See below. |
| `final_round_started(caller_id)` | Someone called QUEENS. | Big "QUEENS!" banner, final-round tint. |
| `peeked(reason, cards)` | A private `peek`: `initial` (2 cards) or `king` (1 card). | Flip those cards up for a few seconds. |
| `left_room(reason)` | I am out of the room. | Back to the menu. |
| `server_error(code, text, request_type)` | The server refused something. `text` is ready to show. Not sent for requests the client makes on its own (`Protocol.BACKGROUND_REQUESTS`). | Toast. Whoever waits for one request compares the `request_id` from `Network.server_error(msg)`. |
| `room_list_changed` | The public room list changed (pushed by the server). | Refresh the list. |

`action_applied(action)`: read it with `Protocol.action_*`.

| `Protocol.action_type(a)` | Fields | Suggested animation |
|---|---|---|
| `ACTION_DRAW` | `action_player`, `action_card_id` (the drawn card), `action_reshuffled` | Deck → drawn slot. Shuffle animation first if reshuffled. |
| `ACTION_DISCARD` | `action_card` (face up), `action_effect` (`none`, `king`, `jack`, `queen`), `action_to_player` (Queen) | Drawn slot → center. Queen: drawn slot → end of the receiver's hand, face down. |
| `ACTION_SWAP` | `action_card` (the hand card that went to the center, face up), `action_card_id` (drawn card now in the hand) | Drawn card → the hand slot; old card → center (flip on the way). |
| `ACTION_KING_PEEK` | `action_card_id` | Lift / glow that card in the actor's hand. |
| `ACTION_JACK_SWAP` | `action_card_id` (actor's card), `action_to_player`, `action_target_card_id` | Two face-down cards cross between the two hands. |
| `ACTION_CALL_QUEENS` | `action_player` | Also see `final_round_started`. |

Card ids are stable while a card is in a hand or in the center (also across
a Jack swap), so you can find "the same card" before and after a move by id.

### Network (`scripts/network.gd`, autoload `Network`)

`state_changed(state)` (`DISCONNECTED`, `CONNECTING`, `CONNECTED`, `RECONNECTING`)
and `connection_error(text)` drive the connection overlay.
`Network.incompatible` is true when the server speaks another protocol version.

| Signal | When |
|---|---|
| `session_ready(in_room)` | The connection is usable: hello received and, if we had a seat, the rejoin answered. `in_room` = back in our seat, fresh state applied. |
| `session_lost` | It stopped being usable. Game input is refused until the next `session_ready`. |

`state_changed(CONNECTED)` only means the socket is open. Ask
`Network.is_connected_to_server()`, which is true between `session_ready` and
`session_lost`.

#### For the app lifecycle (mobile, `app_lifecycle.gd`)

| Call | Effect |
|---|---|
| `Network.set_paused(true)` | App in the background. No reconnect attempts, no timeouts; the session token is kept. The socket is left alone: the OS may or may not kill it. |
| `Network.set_paused(false)` | App in front again. If the link looks alive, it must answer a ping within 5 s or it is replaced. If it is down, it reconnects at once with a new `WebSocketPeer`. |
| `Network.retry_now()` | The same check/reconnect on demand (Retry button, network change). Does nothing while paused. |

All are safe to call repeatedly and in any state. `set_paused` acts only when the
value changes, so forwarding both the focus and the pause notifications is fine.
The server keeps a seat for `reconnect_grace_seconds` (120 s by default); after
that the rejoin fails and `GameState.left_room("session_expired")` fires.

#### Optional server features

`Network.supports(Protocol.FEATURE_*)` says whether this server has a feature.
Hide the control when it is false.

`Network.authenticated`: the server accepted our Steam ticket. Guests have every
feature, so no screen needs it to work.

`Network.asleep`: the server closed the connection because we sat in the menu
for a minute without refreshing the list. It is not an error and there is no
automatic reconnect; the menu wakes it on any input. The room list is refreshed
every 30 s while somebody is there (input in the last 5 minutes).

#### Heartbeat

After 10 s without any message the client sends a `ping`. After 25 s without any
message it drops the socket and reconnects. The server must also say hello, and
answer a rejoin, within 8 s each. The backoff resets only on `session_ready`.

#### Sending

`Network.send(msg)` returns the `request_id`, or `""` when it was refused.
Offline, only `list_rooms`, `create_room` and `join_room` are kept (the newest of
each) and sent after `session_ready`. Game intents are refused and never replayed.

### Keyboard and controller

The actions are in `project.godot`:

| Action | Keyboard | Pad (Xbox names) |
|---|---|---|
| `ui_up/down/left/right` | arrows | D-pad, left stick |
| `ui_accept` | Enter | A |
| `ui_cancel` (undo a half-made choice, close) | Esc | B |
| `draw` | Space | X |
| `discard` | D | LB |
| `snap` | S | Y |
| `queens` | Q | RB |
| `emote` | E | View |
| `pause` (settings) | Esc | Menu |

- Space is not `ui_accept`: a button keeps the focus after a click, and Space
  would press it again (QUEENS, Leave).
- `scripts/input_device.gd` knows what is in use. `InputDevice.prompt("snap")` is
  the name of the button; nodes in the group `input_prompts` get
  `refresh_prompts()` when the device changes.
- `scripts/ui/focus_cursor.gd` frames whatever has the focus. A new control only
  has to be focusable. A screen says where the cursor starts with
  `default_focus() -> Control`.
- Cards and the deck are focusable exactly while a click on them would work.
- A text field edited with a pad opens the Steam keyboard
  (`SteamManager.show_keyboard`).

### Settings

`scripts/ui/settings_panel.gd`, one instance in `app.gd`. Open it with
`get_tree().call_group("app", "open_settings")` or Esc. It is in the group
`back_handler`. All values live in `Effects.settings` (section `[fx]` of
`user://settings.cfg`); music players go on the audio bus `Music`.

### Tutorial (`scripts/tutorial/`)

`tutorial.gd` is one overlay in `app.gd`; the screen behind it is blocked while
`is_open()`.

| Part | What it does |
|---|---|
| `how_to_play.gd` | The rules pages. Open them with `get_tree().call_group("app", "open_how_to_play")`. |
| `rule_picture.gd` | The picture of each page, made of `card.tscn` nodes. |
| `tutorial.gd` | Also the first-launch offer (once, kept in `user://settings.cfg` `[tutorial] offered`) and `start_practice()`: a private room with two easy bots that starts by itself. |
| `coach.gd` | The table's status line during the practice game. It only reads `GameState`. |
| `tutorial_text.gd` | **All** the text, one table. The rules in it follow the server's `RULES.md`; change both together. |

A run with `--profile=...` never gets the first-launch offer, so tests start in
the menu. `--first-launch=1` brings it back.

### Snap, emotes, points

- SNAP (or S) arms, the next hand card clicked is thrown in. A wrong card costs
  a penalty card, so a single click never snaps.
- `Network.emotes` lists the emote ids of the server, `Network.emote(msg)` fires
  for everyone's emotes, mine included.
- `Protocol.card_points(card)` is the only source of card values; `-1` means the
  server did not say, then show nothing.

### Turn countdown

`UI.countdown_chip(color)` returns a chip that shows the time left while its
`active` is true, turns red for the last 5 seconds and hides itself when the
server has no timer. It sits in the opponent plaques and in my own.

### App lifecycle (`scripts/app_lifecycle.gd`, autoload `AppLifecycle`)

| Member | Meaning |
|---|---|
| `entered_background`, `entered_foreground` | The app left the screen / is back. It already calls `Network.set_paused()`; the current scene is frozen in between. |
| `foreground_fps` | Frame cap while in front (0 = vsync). Set this, never `Engine.max_fps`. |
| `back_requested` | Android back button, handled by `scripts/ui/back_handler.gd`. |

**Back button for popups:** a panel that should close on back joins the group
`"back_handler"` and has `handle_back() -> bool` (true = I handled it). In a
room, back opens a "Leave?" dialog.

### Quality preset (`Effects`, setting `quality`)

For the settings screen: `Effects.set_setting("quality", "auto" | "high" | "mobile")`,
saved in `user://settings.cfg` `[fx] quality`. `auto` (default) is mobile on phones
and tablets, high elsewhere. It applies live. Code that draws something costly reads
`Effects.lite` (true = mobile) and listens to `Effects.settings_changed("quality")`.

Mobile means: CRT off, background drawn at a third of the resolution 12 times a
second, one shared material per card look (no tilt, foil or sweep), half the
particles, 60 fps in a room and 30 in the menu. `crt_enabled` follows the preset
only until the player sets it; `Effects.setting("crt_enabled")` is always the value
in effect. Never write uniforms on a card's `Face` material in this mode: it is shared.

### Privacy panel (`scripts/ui/privacy_dialog.gd`)

`PrivacyDialog.open(control)` shows the policy link and **Delete my data** (server
request when supported, with a Steam ticket or the session token; then name, settings
and session on this device). It is in the settings and in the phone and tablet menu,
and works from inside a room too. `AppLifecycle.data_deleted` fires afterwards: a
screen that shows a saved value (name, settings) reloads it then.

### Phones and tablets (`scripts/device.gd`, `scripts/ui/touch_layout.gd`, `scripts/ui/touch_table.gd`)

One logical px is 6/11 pt on a touch screen, so 22 px text is 12 pt and a phone is
about 1470 x 660 logical px. What a new screen or panel has to know:

- Every button, text field and drop-down gets 44 pt by itself, also when created
  later. Something else that takes taps (a panel with `gui_input`) sets
  `custom_minimum_size.y = Device.min_target()`.
- Font sizes below 22 are too small.
- The first `MarginContainer` of a screen receives the safe-area margins.
- Text that says "click" goes through `Device.hint("Click ...", "Tap ...")`.
- `tooltip_text` of a button is shown on a long press.
- A panel taller than 640 px needs a `ScrollContainer`.

Check it with `tools/touch_audit.sh [folder for screenshots]`: it opens every screen
at five sizes and fails on small targets, small text or anything outside the safe
area. A new screen is added in `tests/touch_audit.gd` with one `_audit("name")` call.

## Game screen (`scripts/screens/game_screen.gd`)

### Signals

| Signal | When |
|---|---|
| `intent_sent(type, data)` | I just sent an intent (`Protocol.C_DRAW_CARD`, `C_DISCARD_DRAWN`, `C_SWAP_DRAWN`, `C_KING_PEEK`, `C_JACK_SWAP`, `C_CALL_QUEENS`, `C_SELECT_INITIAL`). The state has **not** changed yet. Good for a click sound or a small "sent" squash. |
| `intent_rejected(code, text)` | The server refused it; nothing changed. The screen already calls `play_shake()` on the affected card if the card has that method. |
| `drop_target_changed(target, card_id)` | While dragging the drawn card: `"center"` (discard), `"hand"` + `card_id` (swap with that card), or `""`. Use it for hover glows on the drop target. |

### Nodes you may restyle or reposition (layout belongs to the visual layer)

| Node | Role | Interaction (logic, keep it) |
|---|---|---|
| `_deck_card` | Deck. | Clickable in step `draw` → `draw_card`. |
| `_drawn_slot` / `_drawn_card` | The drawn card, held apart from the hand. Face visible only to its owner. | Draggable in step `decide`: drop on `_center_slot` → discard, on a hand card → swap. |
| `_center_slot` / `_center_card` | Center pile, face-up top card (`null` right after a Queen). | Drop target. |
| `_hand` (`scripts/ui/hand_view.gd`) | My hand, cards keyed by id. | Click a card: initial selection; `decide` → select, click again → swap; `king_peek` → peek; `jack_swap` → pick my card. |
| `_seats[player_id]` (`scripts/ui/opponent_seat.gd`) | Opponents around the table. `seat.hand_view` holds their face-down cards. | `jack_swap`, after picking my card: click an opponent card → `jack_swap`. |
| `_queens_btn` | QUEENS. | Step `draw` only; first click arms, second click sends `call_queens`. |
| `_discard_btn` | Discard without dragging. | Step `decide` only. |
| `_status`, `_action_label`, `_final_label` | Prompt, last move, final-round counter. | Text only. |

Card node flags the logic sets (`card.gd`): `selected` (picked for selection /
Jack swap / chosen opponent card), `pending` (waiting for the server),
`highlighted` (can be acted on now / current drop target),
`set_interaction(draggable, clickable)`. Restyle how they look, but keep the
properties and the `clicked`, `drag_moved` and `dropped` signals.

## Requests

If the visual layer needs something else from the logic (another signal, a
helper), write it down in `UI-HOOKS-REQUESTS.md` on your branch.
