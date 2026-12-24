class_name Saves
## The game's own folder (user:// of "Direction Down") is one for all versions: saves, profile, settings. A newer
## version may write them in a way an older one reads only in part, and rewrite them, so when a version older than
## the one played last is started, a copy is put aside first.

const FILES := ["settings.cfg", "profile.json", "run_save.json", "servers.cfg"]
const KEEP := 8

## The last before_launch could not make the copy it should have.
static var failed := false


static func game_dir() -> String:
	if Net.has_arg("game-user-dir"):
		return Net.arg("game-user-dir")
	var godot := "godot" if OS.get_name() == "Linux" else "Godot"
	return OS.get_data_dir().path_join(godot).path_join("app_userdata/Direction Down")


## The language the player has the game in, "" if that is the system's choice or there is no game yet. (Settings of
## before version 3 are those of a game that spoke Russian only.)
static func game_language() -> String:
	var cfg := ConfigFile.new()
	if cfg.load(game_dir().path_join("settings.cfg")) != OK:
		return ""
	var chosen := str(cfg.get_value("screen", "language", ""))
	return Lang.MAIN if chosen == "" and int(cfg.get_value("meta", "version", 1)) < 3 else chosen


## Call before starting `version`. Returns the folder of the copy, "" if none was made.
static func before_launch(version: String) -> String:
	failed = false
	var last := str(Prefs.values.last_played)
	if last == "" or VersionOrder.compare(version, last) >= 0:
		Prefs.set_value("last_played", version)
		return ""
	var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	var target := ClientConfig.backups_dir().path_join("%s_%s_to_%s" % [stamp, last, version])
	var copied := false
	for file: String in FILES:
		var from := game_dir().path_join(file)
		if not FileAccess.file_exists(from):
			continue
		DirAccess.make_dir_recursive_absolute(target)
		if DirAccess.copy_absolute(from, target.path_join(file)) != OK:
			# Half a copy is none, and the next start of an older version tries again.
			Files.remove(target)
			failed = true
			return ""
		copied = true
	Prefs.set_value("last_played", version)
	_prune()
	return target if copied else ""


## Lets the oldest copies go, but never the latest of those taken from the newest version: it holds the newest saves,
## and the old versions may since have rewritten all there is after it.
static func _prune() -> void:
	var dir := DirAccess.open(ClientConfig.backups_dir())
	if dir == null:
		return
	# "<date>_<time>_<from>_to_<to>": by name is by time.
	var names := Array(dir.get_directories())
	names.sort()
	var named := RegEx.create_from_string("^\\d{4}-\\d\\d-\\d\\d_\\d\\d-\\d\\d-\\d\\d_(.+)_to_(.+)$")
	var newest := ""
	var precious := ""
	for name: String in names:
		var found := named.search(name)
		if found and (newest == "" or VersionOrder.compare(found.get_string(1), newest) >= 0):
			newest = found.get_string(1)
			precious = name
	var most := KEEP
	if precious != "":
		names.erase(precious)
		most -= 1
	while names.size() > most:
		Files.remove(ClientConfig.backups_dir().path_join(names.pop_front()))
