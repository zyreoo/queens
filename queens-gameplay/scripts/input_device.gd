extends RefCounted
## What the player uses right now: mouse, keyboard or a pad. app.gd feeds it
## every event; when the kind changes, nodes in the group "input_prompts" get
## refresh_prompts().

enum Kind { MOUSE, KEYS, PAD }

const GROUP := "input_prompts"
const STICK_THRESHOLD := 0.5
## Names of the face and shoulder buttons by position (SDL order).
const PAD_NAMES := {
	"xbox": {JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
		JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB", JOY_BUTTON_BACK: "View", JOY_BUTTON_START: "Menu"},
	"playstation": {JOY_BUTTON_A: "Cross", JOY_BUTTON_B: "Circle", JOY_BUTTON_X: "Square", JOY_BUTTON_Y: "Triangle",
		JOY_BUTTON_LEFT_SHOULDER: "L1", JOY_BUTTON_RIGHT_SHOULDER: "R1", JOY_BUTTON_BACK: "Share", JOY_BUTTON_START: "Options"},
	"nintendo": {JOY_BUTTON_A: "B", JOY_BUTTON_B: "A", JOY_BUTTON_X: "Y", JOY_BUTTON_Y: "X",
		JOY_BUTTON_LEFT_SHOULDER: "L", JOY_BUTTON_RIGHT_SHOULDER: "R", JOY_BUTTON_BACK: "-", JOY_BUTTON_START: "+"},
}

static var kind: Kind = Kind.MOUSE
static var pad_style := "xbox"


## Returns true when the kind changed.
static func feed(event: InputEvent) -> bool:
	var was := kind
	var was_style := pad_style
	if event is InputEventMouseButton or event is InputEventScreenTouch \
			or (event is InputEventMouseMotion and (event as InputEventMouseMotion).relative.length() > 2.0):
		kind = Kind.MOUSE
	elif event is InputEventKey and event.pressed:
		kind = Kind.KEYS
	elif (event is InputEventJoypadButton and event.pressed) \
			or (event is InputEventJoypadMotion and absf(event.axis_value) > STICK_THRESHOLD):
		kind = Kind.PAD
		pad_style = style_of(Input.get_joy_name(event.device))
	return kind != was or pad_style != was_style


static func style_of(joy_name: String) -> String:
	var n := joy_name.to_lower()
	for word in ["ps3", "ps4", "ps5", "playstation", "dualshock", "dualsense", "sony"]:
		if n.contains(word):
			return "playstation"
	for word in ["nintendo", "switch", "joy-con"]:
		if n.contains(word):
			return "nintendo"
	return "xbox"  # also the Steam Deck


## The button or key of an action on the device in use, e.g. "Space" or "X".
static func prompt(action: String) -> String:
	for e in InputMap.action_get_events(action):
		if kind == Kind.PAD and e is InputEventJoypadButton:
			return PAD_NAMES[pad_style].get(e.button_index, "")
		if kind != Kind.PAD and e is InputEventKey:
			return OS.get_keycode_string(e.keycode if e.keycode != KEY_NONE else e.physical_keycode)
	return ""


## "SNAP" on mouse and keys, "SNAP (Y)" on a pad, where nothing else tells.
static func labelled(text: String, action: String) -> String:
	return "%s (%s)" % [text, prompt(action)] if kind == Kind.PAD else text
