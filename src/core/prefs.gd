class_name Prefs
## The client's own settings, client.cfg in the data folder.

const DEFAULTS := {
	"selected": "",
	"show_test": false,
	"language": "",
	"text_scale": 1.0,
	"volume": 0.7,
	"calm": false,
	# What the client does while the game runs: "minimize", "stay" or "quit".
	"on_launch": "minimize",
	# The version started last: before an older one, the saves are copied aside.
	"last_played": "",
	# The client that ran last: a newer one says that it was updated.
	"last_client": "",
	# The repositories of community mods the player was told about before installing.
	"trusted_mods": [],
}

static var values: Dictionary = DEFAULTS.duplicate()


static func load_file() -> void:
	values = DEFAULTS.duplicate()
	var cfg := ConfigFile.new()
	if cfg.load(ClientConfig.settings_path()) != OK:
		return
	for key: String in DEFAULTS:
		var value: Variant = cfg.get_value("client", key, DEFAULTS[key])
		if typeof(value) == typeof(DEFAULTS[key]):
			values[key] = value
	values.text_scale = clampf(values.text_scale, 0.9, 1.4)
	values.volume = clampf(values.volume, 0.0, 1.0)


static func set_value(key: String, value: Variant) -> void:
	values[key] = value
	var cfg := ConfigFile.new()
	cfg.load(ClientConfig.settings_path())
	cfg.set_value("client", key, value)
	DirAccess.make_dir_recursive_absolute(ClientConfig.data_dir)
	var err := cfg.save(ClientConfig.settings_path())
	if err != OK:
		push_warning("cannot save the client's settings: %s" % error_string(err))
