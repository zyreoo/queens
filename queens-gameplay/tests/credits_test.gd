extends SceneTree
## Headless test of Settings > Credits (scripts/ui/credits_dialog.gd): the entries
## that must be shown, the licence texts that must ship, and that every export
## preset packs them.
##   Godot --headless --path queens-gameplay -s res://tests/credits_test.gd -- --profile=creditstest
## Exits 0 when every check passes, 1 otherwise.

const AUDIO_SAMPLE := "user://credits_test_audio.md"

var failures := 0
var checks := 0
# Loaded in _run: these scripts use the autoloads, which do not exist yet when
# this one is compiled.
var CreditsDialog: GDScript
var SettingsPanel: GDScript


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("[credits] FAIL: " + what)


func _run() -> void:
	CreditsDialog = load("res://scripts/ui/credits_dialog.gd")
	SettingsPanel = load("res://scripts/ui/settings_panel.gd")
	# What the page says.
	var credits: String = CreditsDialog.credits_text("user://no_such_file.md")
	for needed in ["QUEENS", "Godot Engine", "godotengine.org/license", "GodotSteam", "Valve Corporation",
			"m6x11", "Daniel Linssen", "Canva", CreditsDialog.NO_AUDIO_FILE]:
		check(credits.contains(needed), "the credits name: " + needed)
	check(not credits.contains("{audio}"), "the sound placeholder is filled in")
	check(not credits.contains("["), "no unfilled [BLANK] is ever shown")
	var file := FileAccess.get_file_as_string(CreditsDialog.CREDITS_PATH)
	check(file.contains("\nA card game by "), "the file has the author line")
	if file.contains("["):
		print("[credits] note: licenses/CREDITS.txt still has a blank for the owner to fill in")
	else:
		check(credits.contains("A card game by "), "the author line is shown")

	# The audio list, when the audio folder brings one.
	var f := FileAccess.open(AUDIO_SAMPLE, FileAccess.WRITE)
	f.store_string("# Audio licences\n\n| File | Author | Licence |\n|---|---|---|\n| `card_flip.ogg` | **Jane Doe** | [CC0](https://example.org/cc0) |\n\n- music: *none*\n")
	f.close()
	var with_audio: String = CreditsDialog.credits_text(AUDIO_SAMPLE)
	check(with_audio.contains("card_flip.ogg - Jane Doe - CC0 (https://example.org/cc0)"), "a table row of the audio list is shown as text")
	check(not with_audio.contains(CreditsDialog.NO_AUDIO_FILE) and not with_audio.contains("|") and not with_audio.contains("**"),
		"the audio list replaces the fallback, without Markdown marks")
	check(CreditsDialog.licenses_text(AUDIO_SAMPLE).contains("Jane Doe"), "the licence page has the audio list too")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(AUDIO_SAMPLE))
	# The real list: its authors on one page, every file on the other.
	var real: String = CreditsDialog.credits_text()
	check(real.contains("Sound effects by Kenney (kenney.nl). Music by Abstraction (abstractionmusic.com).") and not real.contains("Suggested"),
		"the credits name the authors of the sounds")
	var listed: String = CreditsDialog.licenses_text()
	var unlisted: Array = []
	for folder in ["music", "sfx"]:
		for sound in DirAccess.get_files_at("res://assets/audio/" + folder):
			if sound.ends_with(".ogg") and not listed.contains("%s/%s - " % [folder, sound]):
				unlisted.append(sound)
	check(unlisted.is_empty(), "the licence page lists every sound file: %s" % [unlisted])
	check(CreditsDialog.plain_line("## Music") == "Music" and CreditsDialog.plain_line("|---|:--|") == "", "headings and table rules")

	# The licence texts that must reach the player.
	var licenses: String = CreditsDialog.licenses_text()
	check(licenses.contains("Godot Engine contributors") and licenses.contains("Permission is hereby granted, free of charge"),
		"Godot's licence text")
	check(licenses.contains("GP Garcia, Chris Ridenour, and Contributors"), "GodotSteam's licence text")
	check(licenses.contains("free to use with attribution") and licenses.contains("Daniel Linssen"), "the font author's terms")
	for part in ["The FreeType Project", "Mbed TLS", "# FTL", "# Apache-2.0"]:
		check(licenses.contains(part), "third-party notice: " + part)
	for entry in CreditsDialog.LICENSE_FILES:
		check(FileAccess.file_exists(entry[1]), "file exists: " + str(entry[1]))
	check(FileAccess.get_file_as_string("res://licenses/GodotSteam.txt") == FileAccess.get_file_as_string("res://addons/godotsteam/license.md"),
		"licenses/GodotSteam.txt is the add-on's own licence file")

	# They are plain files, so every export preset has to name them.
	var presets := 0
	for line in FileAccess.get_file_as_string("res://export_presets.cfg").split("\n"):
		if line.begins_with("include_filter="):
			presets += 1
			check(line.contains("licenses/*") and line.contains("assets/audio/LICENSES.md"), "an export preset packs the licences: " + line)
		if line.begins_with("exclude_filter="):
			check(not line.contains("licenses"), "no export preset leaves the licences out")
	check(presets >= 3, "export presets found")

	# The panel: opened from the settings, two pages, keys and pads stay inside.
	var settings: Control = SettingsPanel.new()
	root.add_child(settings)
	settings.open()
	await process_frame
	var before := root.gui_get_focus_owner()
	var found := settings.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text == "Credits")
	check(found.size() == 1, "the settings have one Credits button")
	if found.is_empty():
		_finish()
		return
	(found[0] as Button).pressed.emit()
	await process_frame
	var dialog: Control = settings.get_node_or_null("CreditsDialog")
	check(dialog != null, "Credits opens the panel")
	check(dialog.shown_text().contains("Daniel Linssen") and not dialog.shown_text().contains("# "), "the panel shows the credits, headings without their mark")
	check(dialog.is_ancestor_of(root.gui_get_focus_owner()), "the panel takes the focus")
	var bar: VScrollBar = (dialog.get("_text") as RichTextLabel).get_v_scroll_bar()
	(dialog.get("_page_btn") as Button).pressed.emit()
	await process_frame
	await process_frame
	check(dialog.shown_text().contains("Permission is hereby granted") and (dialog.get("_title") as Label).text == "Licenses", "the second page shows the licences")
	check((dialog.get("_page_btn") as Button).text == "Credits", "the button leads back")
	var top := bar.value
	for action in ["ui_down", "ui_down", "ui_left", "ui_right", "ui_focus_next", "ui_up"]:
		var e := InputEventAction.new()
		e.action = action
		e.pressed = true
		root.push_input(e)
		check(root.gui_get_focus_owner() != null and dialog.is_ancestor_of(root.gui_get_focus_owner()), "focus stays inside after " + action)
	check(bar.value > top, "down scrolls the text (%d)" % int(bar.value))
	var cancel := InputEventAction.new()
	cancel.action = "ui_cancel"
	cancel.pressed = true
	root.push_input(cancel)
	await process_frame
	await process_frame
	check(not is_instance_valid(dialog) and settings.visible, "cancel closes the credits, not the settings")
	check(root.gui_get_focus_owner() == before, "and gives the focus back")
	_finish()


func _finish() -> void:
	print("[credits] %d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)
