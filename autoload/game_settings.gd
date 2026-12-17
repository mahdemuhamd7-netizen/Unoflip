extends Node
## Persistent user settings (user://settings.cfg). Autoloaded as GameSettings.
## Audio buses and vibration are applied by the audio/haptics systems (phase 4)
## through the `changed` signal.

signal changed(section: String, key: String, value: Variant)

const PATH := "user://settings.cfg"
const GAME_TITLE := "FLIPSIDE"
## "relay://" = no server needed: the room creator's phone hosts the match and
## players connect through a free public MQTT broker (encrypted).
## A dedicated server address (wss://...) can be typed in the online menu.
const DEFAULT_SERVER_URL := "relay://public"

const DEFAULTS := {
	"general": {"language": "ar"},
	"audio": {"master": 1.0, "music": 0.7, "sfx": 1.0},
	"graphics": {"quality": "high", "particles": true, "fps_limit": 60},
	"haptics": {"vibration": true},
	"network": {"server_url": DEFAULT_SERVER_URL},
}

var _cfg := ConfigFile.new()


func _ready() -> void:
	load_settings()
	apply_language()


func load_settings() -> void:
	_cfg = ConfigFile.new()
	_cfg.load(PATH) # missing file is fine: defaults are used
	for section in DEFAULTS:
		for key in DEFAULTS[section]:
			if not _cfg.has_section_key(section, key):
				_cfg.set_value(section, key, DEFAULTS[section][key])


func save_settings() -> void:
	var err := _cfg.save(PATH)
	if err != OK:
		push_error("Could not save settings: %s" % error_string(err))


func get_value(section: String, key: String) -> Variant:
	return _cfg.get_value(section, key, DEFAULTS.get(section, {}).get(key))


func set_value(section: String, key: String, value: Variant) -> void:
	_cfg.set_value(section, key, value)
	save_settings()
	if section == "general" and key == "language":
		apply_language()
	changed.emit(section, key, value)


func apply_language() -> void:
	TranslationServer.set_locale(str(get_value("general", "language")))


func is_rtl() -> bool:
	return str(get_value("general", "language")) == "ar"


func server_url() -> String:
	var u := str(get_value("network", "server_url")).strip_edges()
	# Old builds saved the local test address; move them to the relay.
	if u == "" or u == "ws://127.0.0.1:8910":
		return DEFAULT_SERVER_URL
	return u
