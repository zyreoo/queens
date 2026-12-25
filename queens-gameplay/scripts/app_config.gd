extends RefCounted
## Client configuration: server URL, player name, per-instance profile.
##
## Server URL precedence (first non-empty wins):
##   1. command line   --server=ws://host:port
##   2. user://settings.cfg   [network] server_url  (menu: Advanced -> Server)
##   3. project.godot   application/config/server_url.release in release exports,
##      application/config/server_url in the editor and debug builds
##   4. DEFAULT_SERVER_URL (editor and debug builds only)
## See CONFIG.md.
## A URL without a path gets the server's WebSocket path "/ws" appended
## (ws://localhost:8080 -> ws://localhost:8080/ws).
##
## --profile=NAME gives an instance its own session file
## (user://session_NAME.cfg) so two clients on one machine do not share a
## rejoin token. --name=NAME overrides the saved player name.
##
## Command-line values are read from both OS.get_cmdline_user_args() (after
## "--") and OS.get_cmdline_args().
##
## Effects settings (CRT, motion, game speed, volume) live in the [fx]
## section, via load_section / save_section (see scripts/effects.gd).
##
## Usage: const AppConfig = preload("res://scripts/app_config.gd")

const DEFAULT_SERVER_URL := "ws://localhost:8080"
const PROJECT_SETTING := "application/config/server_url"
## Marks a server_url.release that was never filled in (see CONFIG.md).
const PLACEHOLDER := "REPLACE-ME"
const SETTINGS_PATH := "user://settings.cfg"


static func cmdline_value(key: String) -> String:
	var prefix := "--%s=" % key
	var args := PackedStringArray()
	args.append_array(OS.get_cmdline_user_args())
	args.append_array(OS.get_cmdline_args())
	for a in args:
		if a.begins_with(prefix):
			return a.substr(prefix.length()).strip_edges()
	return ""


const WS_PATH := "/ws"


static func server_url() -> String:
	var v := cmdline_value("server")
	if v.is_empty():
		v = custom_server_url()
	if v.is_empty():
		return default_server_url()
	return normalize_url(v)


## The URL this build ships with, ignoring --server and the saved override.
static func default_server_url() -> String:
	# get_setting() ignores feature overrides such as ".release".
	var v := str(ProjectSettings.get_setting_with_override(PROJECT_SETTING)).strip_edges()
	if v.is_empty() or v == "<null>":
		v = "wss://%s.example" % PLACEHOLDER if not OS.is_debug_build() else DEFAULT_SERVER_URL
	return normalize_url(v)


## How to name the server at `u` to the player: only an address that somebody
## chose is spelled out, the game's own is "the server".
static func server_label(u: String) -> String:
	return "the server" if u == default_server_url() else u


## The URL saved from the menu's Advanced -> Server field ("" = use the default).
static func custom_server_url() -> String:
	return str(_settings().get_value("network", "server_url", "")).strip_edges()


static func save_custom_server_url(u: String) -> void:
	save_section("network", {"server_url": u.strip_edges()})


## "" when `u` can be used as a server URL, else what is wrong with it.
static func url_problem(u: String) -> String:
	u = u.strip_edges()
	if u.is_empty():
		return "Enter a server address."
	var full := normalize_url(u)
	if not (full.begins_with("ws://") or full.begins_with("wss://")):
		return "The address must start with ws:// or wss://."
	var host := full.substr(full.find("://") + 3).get_slice("/", 0)
	if host.is_empty() or host.begins_with(":") or host.contains(" "):
		return "That is not a valid server address."
	return ""


static func normalize_url(u: String) -> String:
	var scheme_end := u.find("://")
	if scheme_end < 0:
		u = "ws://" + u
		scheme_end = 2
	var rest := u.substr(scheme_end + 3)
	if rest.find("/") < 0:
		u += WS_PATH
	return u


## Build number for the server's version check, from application/config/version:
## 1.2.3 -> 10203. Grows with every release as long as the parts stay below 100.
static func build_number() -> int:
	var parts := str(ProjectSettings.get_setting("application/config/version", "0.0.0")).split(".")
	var n := 0
	for i in 3:
		n = n * 100 + clampi(parts[i].to_int() if i < parts.size() else 0, 0, 99)
	return n


## application/config/<key> with its feature overrides (.ios, .android), or "" while
## it still holds a placeholder. Keys: privacy_url, store_url.
static func release_url(key: String) -> String:
	var v := str(ProjectSettings.get_setting_with_override("application/config/" + key)).strip_edges()
	return "" if v == "<null>" or v.contains(PLACEHOLDER) or v.contains("CHANGEME") else v


static func profile() -> String:
	return cmdline_value("profile").validate_filename()


static func session_path() -> String:
	var p := profile()
	if p.is_empty():
		return "user://session.cfg"
	return "user://session_%s.cfg" % p


static func player_name() -> String:
	var n := cmdline_value("name")
	if not n.is_empty():
		return n
	return str(_settings().get_value("player", _name_key(), "")).strip_edges()


static func save_player_name(player_name: String) -> void:
	var cfg := _settings()
	cfg.set_value("player", _name_key(), player_name)
	var err := cfg.save(SETTINGS_PATH)
	if err != OK:
		push_warning("Could not save %s (error %d)" % [SETTINGS_PATH, err])


## Values of `section` in user://settings.cfg, falling back to `defaults`
## (keys not in `defaults` are ignored; types follow the defaults).
static func load_section(section: String, defaults: Dictionary) -> Dictionary:
	var cfg := _settings()
	var out := {}
	for k in defaults:
		out[k] = cfg.get_value(section, k, defaults[k])
	return out


## True when the player saved this key (load_section cannot tell it from a default).
static func has_value(section: String, key: String) -> bool:
	return _settings().has_section_key(section, key)


## Writes every key of `values` into `section`, keeping the other sections.
static func save_section(section: String, values: Dictionary) -> void:
	var cfg := _settings()
	for k in values:
		cfg.set_value(section, k, values[k])
	var err := cfg.save(SETTINGS_PATH)
	if err != OK:
		push_warning("Could not save %s (error %d)" % [SETTINGS_PATH, err])


static func _name_key() -> String:
	var p := profile()
	return "name" if p.is_empty() else "name_" + p


static func _settings() -> ConfigFile:
	var cfg := ConfigFile.new()
	# A missing file is normal on first launch; anything else is worth a warning.
	var err := cfg.load(SETTINGS_PATH)
	if err != OK and err != ERR_FILE_NOT_FOUND:
		push_warning("Could not read %s (error %d)" % [SETTINGS_PATH, err])
	return cfg
