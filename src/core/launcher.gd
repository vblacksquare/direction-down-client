class_name Launcher
extends RefCounted
## Starts an installed version with the client's mods and watches it.

var pid := -1
var version := ""
var log_path := ""
var started := 0
## The game was started by a client that has closed since: only the system says whether it still runs.
var adopted := false

var _program := ""
var _asked := 0
var _alive := false


## "" or "ERR_...|values".
func launch(record: Dictionary) -> String:
	if is_running():
		return "ERR_RUNNING"
	var missing := Library.missing_file(record)
	if missing != "":
		return "ERR_BROKEN|" + missing.get_file()
	var program := Library.executable(record)
	DirAccess.make_dir_recursive_absolute(ClientConfig.logs_dir())
	DirAccess.make_dir_recursive_absolute(ClientConfig.mods_dir())
	version = record.version
	log_path = ClientConfig.logs_dir().path_join("game-%s.log" % version)
	Saves.before_launch(version)
	pid = OS.create_process(program, arguments(record))
	adopted = false
	started = Time.get_ticks_msec()
	if pid <= 0:
		return "ERR_LAUNCH"
	# For a client opened while this game runs.
	JsonFile.write(_note(), {"pid": pid, "program": program.get_file(), "version": version})
	return ""


## Takes up the game an earlier client started, if it still runs.
func adopt() -> bool:
	var note := JsonFile.read(_note())
	var found := int(note.get("pid", 0))
	if not Procs.runs(found, str(note.get("program", ""))):
		return false
	pid = found
	version = str(note.get("version", ""))
	log_path = ClientConfig.logs_dir().path_join("game-%s.log" % version)
	_program = str(note.program)
	adopted = true
	_alive = true
	_asked = Time.get_ticks_msec()
	return true


## The command line of the game: its log, then after "--" the shared mods.
func arguments(_record: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	out.append_array(Net.arg("game-engine-args", "").split(" ", false))
	out.append_array(["--log-file", log_path, "--",
		"--mods-dir=" + ClientConfig.mods_dir(), "--mods-cfg=" + ClientConfig.mods_cfg()])
	out.append_array(Net.arg("game-args", "").split(" ", false))
	return out


func is_running() -> bool:
	if pid <= 0:
		return false
	if not adopted:
		return OS.is_process_running(pid)
	# Asking the system starts a process: not at every frame.
	if Time.get_ticks_msec() - _asked >= 2000:
		_asked = Time.get_ticks_msec()
		_alive = Procs.runs(pid, _program)
	return _alive


## The exit code of a game that has ended.
func exit_code() -> int:
	return OS.get_process_exit_code(pid) if pid > 0 and not adopted else 0


## The last lines of the game's log that say what went wrong.
func errors_in_log(most: int = 4) -> PackedStringArray:
	var out := PackedStringArray()
	for line in FileAccess.get_file_as_string(log_path).split("\n"):
		if line.begins_with("ERROR") or line.begins_with("SCRIPT ERROR") or "[mods]" in line and "failed" in line:
			out.append(line.strip_edges().left(160))
	return out.slice(maxi(out.size() - most, 0))


func _note() -> String:
	return ClientConfig.data_dir.path_join("game.json")


func stop() -> void:
	if is_running():
		OS.kill(pid)
