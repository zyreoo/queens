# UI hooks the visual layer needs from the client

Written by the UI session (branch `claude/ui-balatro-54fb4e`). Everything here
is optional: where a hook is missing the UI derives the event by diffing
consecutive `GameState.game` snapshots. Explicit hooks are cleaner and avoid
double-firing after a reconnect.

## Signals on `GameState` (preferred)

| Signal | When | UI reaction |
|---|---|---|
| `turn_started(player_id: String)` | `turn_player_id` changed | "YOUR TURN" banner, deck glow, plaque pulse |
| `card_drawn(player_id, card: Dictionary)` | step became `decide` | flip the drawn card into the slot, deck pop |
| `card_discarded(player_id, card, from_hand: bool)` | centre card changed | fly card to discard pile with trail |
| `card_swapped(player_id, hand_card_id)` | `swap_drawn` accepted | drawn card flies into the hand slot, old card flies to discard |
| `king_peek_started(player_id)` / `king_peeked(card)` | step `king_peek`, then `peek` msg | "KING" banner, flip + hold 4 s |
| `jack_swap_started(player_id)` / `jack_swapped(a_player, a_card, b_player, b_card)` | step `jack_swap`, then state | "JACK" banner, two cards cross |
| `queen_passed(from_player, to_player, card_id)` | effect queen | magenta burst, fly to next hand |
| `queens_called(player_id, final_turns_left: int)` | `queens_called_by` set | "QUEENS!" banner + screen shake, last-round chip |
| `action_rejected(code, text, card_id: String)` | server `error` for a card action | `card.play_shake()` on that card, toast |

## Calls into the card (already available on my branch)

`card.play_flip()`, `card.play_shake()`, `card.play_fly_to(global_pos, on_done)`,
`card.play_land()`, `card.set_glow(color)`. `set_card()` flips automatically
when a visible card changes face.

## Layout hooks in `game_screen.gd`

Please keep these node names / members so I can restyle without touching logic:
`_hand`, `_seats`, `_center_slot`, `_deck_card`, `_status`, `_action_label`,
`_queens_btn`. If you add the drawn-card slot and discard pile for protocol v2,
name them `_drawn_slot` and `_discard` and build them through
`scripts/ui/card_slot.gd` / `scripts/ui/discard_pile.gd` from my branch when it
is merged (both expose `setup(card_size)`; the pile has `set_cards(list)` and
`get_drop_rect()`).
