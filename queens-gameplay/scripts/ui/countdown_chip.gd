extends PanelContainer
## Turn countdown chip ("0:12"), red and ticking for the last seconds. Built by
## UI.countdown_chip(); the owner only sets `active`. Reads the time left from
## GameState (server clock), and hides itself when the server sent no deadline.

const URGENT_SECONDS := 5

## Show the countdown here (this player is the one who must act).
var active := false
## Tick for the last seconds (only for the local player).
var ticks := false
var calm_color := Color.WHITE
## Set by UI.countdown_chip() when chips are theme nine-patches (no StyleBoxFlat to tint).
var calm_variation: StringName = &""
var urgent_variation: StringName = &""
var calm_text := Color.WHITE
var urgent_text := Color.WHITE
var urgent_color := Color.RED

var _shown := -1


func _ready() -> void:
	visible = false


func _process(_delta: float) -> void:
	var left: float = GameState.turn_seconds_left() if active else -1.0
	visible = left >= 0.0
	if not visible:
		_shown = -1
		return
	var secs := ceili(left)
	if secs == _shown:
		return
	_shown = secs
	(get_node("Text") as Label).text = "%d:%02d" % [secs / 60, secs % 60]
	var urgent := secs <= URGENT_SECONDS
	var sb := get_theme_stylebox("panel") as StyleBoxFlat
	if sb != null:
		sb.bg_color = urgent_color if urgent else calm_color
		sb.border_color = sb.bg_color.darkened(0.45)
	elif urgent_variation != &"":  # theme chip (Canva nine-patch): swap the variation instead
		theme_type_variation = urgent_variation if urgent else calm_variation
		(get_node("Text") as Label).add_theme_color_override("font_color", urgent_text if urgent else calm_text)
	if urgent:
		Effects.punch_scale(self, 1.2, 0.25)
		if ticks and secs > 0:
			AudioManager.play("score_tick")
