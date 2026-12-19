extends PanelContainer
## An opponent around the table: name, card count, turn indicator, face-down hand.

const Protocol = preload("res://scripts/protocol.gd")
const UI = preload("res://scripts/ui/ui.gd")
const HandView = preload("res://scripts/ui/hand_view.gd")

const SEAT_SIZE := Vector2(340, 200)

## A card of this opponent was clicked while the seat is pickable (Jack swap).
signal card_picked(player_id: String, card: Control)

var player_id := ""
var hand_view  # HandView

var _name_label: Label
var _info_label: Label
var _style_idle: StyleBoxFlat
var _style_turn: StyleBoxFlat


func _init() -> void:
	custom_minimum_size = SEAT_SIZE
	size = SEAT_SIZE
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style_idle = UI.panel_style(Color(0, 0, 0, 0.35), Color(1, 1, 1, 0.15), 2)
	_style_turn = UI.panel_style(Color(0.25, 0.2, 0.02, 0.6), UI.COLOR_ACCENT, 4)
	add_theme_stylebox_override("panel", _style_idle)

	var v := UI.vbox(4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(v)
	_name_label = UI.label("", 28)
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_name_label)
	_info_label = UI.label("", 20, UI.COLOR_MUTED)
	_info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_info_label)
	hand_view = HandView.new()
	hand_view.card_size = Vector2(60, 90)
	hand_view.spacing = 6.0
	hand_view.custom_minimum_size = Vector2(300, 100)
	hand_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(hand_view)
	hand_view.card_clicked.connect(func(card: Control) -> void: card_picked.emit(player_id, card))


## Let the local player click this opponent's cards (Jack swap target).
func set_pickable(on: bool, highlighted_id: String = "") -> void:
	for node in hand_view.cards():
		node.set_interaction(false, on)
		node.highlighted = on
		node.selected = node.card_id == highlighted_id


## hand: game.View hand entry; info: room player entry.
func update_seat(id: String, display_name: String, hand: Dictionary, info: Dictionary, is_turn: bool, status_text: String) -> void:
	player_id = id
	_name_label.text = display_name
	var cards := Protocol.hand_cards(hand)
	hand_view.set_cards(cards)
	var parts := PackedStringArray(["%d cards" % cards.size()])
	if not info.is_empty() and not Protocol.player_connected(info):
		var until := Protocol.player_disconnected_until(info)
		var left := until - int(Time.get_unix_time_from_system())
		parts.append("disconnected (%d:%02d)" % [left / 60, left % 60] if until > 0 and left > 0 else "disconnected")
	if not status_text.is_empty():
		parts.append(status_text)
	_info_label.text = " · ".join(parts)
	_info_label.add_theme_color_override("font_color",
		UI.COLOR_ERROR if (not info.is_empty() and not Protocol.player_connected(info)) else UI.COLOR_MUTED)
	add_theme_stylebox_override("panel", _style_turn if is_turn else _style_idle)
	_name_label.add_theme_color_override("font_color", UI.COLOR_ACCENT if is_turn else UI.COLOR_TEXT)
