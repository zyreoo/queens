extends Control
## Game over: scores and hands exactly as the server computed them.

const Protocol = preload("res://scripts/protocol.gd")
const UI = preload("res://scripts/ui/ui.gd")
const HandView = preload("res://scripts/ui/hand_view.gd")

var _col: VBoxContainer
var _title: Label
var _reason: Label
var _rows: VBoxContainer
var _again_btn: Button
var _status: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(UI.background())
	_col = UI.centered_column(self, 1100)
	_title = UI.label("", 64, UI.COLOR_ACCENT)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_col.add_child(_title)
	_reason = UI.label("", 26, UI.COLOR_MUTED)
	_reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_col.add_child(_reason)
	_col.add_child(HSeparator.new())
	_rows = UI.vbox(8)
	_col.add_child(_rows)
	_col.add_child(HSeparator.new())
	var buttons := UI.hbox()
	_again_btn = UI.button("Play again", _on_again)
	_again_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(_again_btn)
	var menu_btn := UI.button("Back to menu", func() -> void: GameState.leave_room())
	menu_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(menu_btn)
	_col.add_child(buttons)
	_status = UI.label("", 24, UI.COLOR_MUTED)
	_col.add_child(_status)
	GameState.server_error.connect(_on_server_error)
	_render()


func _render() -> void:
	var res := Protocol.result(GameState.game)
	if res.is_empty():
		_title.text = "Game over"
		return
	var me: String = GameState.player_id
	var winners := Protocol.result_winners(res)
	var reason := Protocol.result_reason(res)

	if reason == Protocol.REASON_ABANDONED:
		_title.text = "Game abandoned"
	elif winners.has(me):
		_title.text = "You win!" if winners.size() == 1 else "Shared win!"
	elif winners.size() == 1:
		_title.text = "%s wins" % GameState.player_name(str(winners[0]))
	else:
		_title.text = "Game over"

	if reason == Protocol.REASON_QUEENS:
		_reason.text = "%s called QUEENS. Lowest score wins; the caller loses ties." % GameState.player_name(Protocol.result_called_by(res))
	elif reason == Protocol.REASON_DECK_EMPTY:
		_reason.text = "No cards left to draw. Lowest score wins."
	elif reason == Protocol.REASON_ABANDONED:
		_reason.text = "%s left the game. Nobody wins." % GameState.player_name(Protocol.result_left_player(res))
	else:
		_reason.text = reason

	for pr in Protocol.result_players(res):
		if not (pr is Dictionary):
			continue
		var id := Protocol.result_player_id(pr)
		var row := UI.hbox(20)
		var is_winner := winners.has(id)
		var name_text: String = GameState.player_name(id) + (" (you)" if id == me else "")
		var name_label := UI.label(name_text, 30, UI.COLOR_ACCENT if is_winner else UI.COLOR_TEXT)
		name_label.custom_minimum_size = Vector2(260, 0)
		row.add_child(name_label)
		var score_label := UI.label("%d pts" % Protocol.result_score(pr), 30, UI.COLOR_ACCENT if is_winner else UI.COLOR_TEXT)
		score_label.custom_minimum_size = Vector2(120, 0)
		row.add_child(score_label)
		var hand = HandView.new()
		hand.card_size = Vector2(60, 90)
		hand.spacing = 8.0
		hand.custom_minimum_size = Vector2(600, 100)
		hand.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(hand)
		hand.set_cards(Protocol.result_hand(pr))
		_rows.add_child(row)


func _on_server_error(_code: String, text: String, _request_type: String) -> void:
	_status.text = text
	_again_btn.disabled = false


func _on_again() -> void:
	# Rematch = everyone marks ready again (PROTOCOL.md "Rematch").
	Network.send(Protocol.set_ready(true))
	_again_btn.disabled = true
	GameState.acknowledge_result()
