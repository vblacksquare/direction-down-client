class_name Launcher
extends RefCounted
## Starts an installed version with the client's mods and watches it.
##
## Since macOS 15 a program needs the player's leave to reach other computers of the local network or a VPN, and what
## counts is the leave of the program that started it. A game started as a part of the client is therefore judged by the
## client's (which may be an older client still, see SelfUpdate): it sees the servers around and cannot join them. So
## there the system opens the game, as from the Finder: it asks for itself and is judged by its own.

const OPEN := "/usr/bin/open"
const REPORTS := "Library/Logs/DiagnosticReports"

## The game, or OPEN, which waits for the game to end.
var pid := -1
var version := ""
var log_path := ""
var started := 0
## The game was started by a client that has closed since: only the system says whether it still runs.
var adopted := false
## The system opened the game: `pid` is OPEN's.
var opened := false

var _record: Dictionary = {}
var _started_unix := 0.0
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
	adopted = false
	_record = record
	_started_unix = Time.get_unix_time_from_system()
	var app := app_of(program) if opens_apps(OS.get_name(), OS.get_version()) else ""
	opened = app != ""
	pid = OS.create_process(OPEN, open_arguments(app, arguments(record))) if opened \
		else OS.create_process(program, arguments(record))
	started = Time.get_ticks_msec()
	if pid <= 0:
		return "ERR_LAUNCH"
	_write_note()
	return ""


## For a client opened while this game runs.
func _write_note() -> void:
	JsonFile.write(_note(), {"pid": pid, "program": Library.executable(_record).get_file(), "version": version})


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
	opened = false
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


## Whether the system is to open the game on this one: on macOS since it guards the local network.
static func opens_apps(system: String, system_version: String) -> bool:
	return system == "macOS" and int(system_version.get_slice(".", 0)) >= 15


## The .app `program` is the program of, "" if of none.
static func app_of(program: String) -> String:
	var at := program.rfind(".app/Contents/MacOS/")
	return program.left(at + 4) if at > 0 else ""


## A new copy of the app, waited for. HOME is said because an opened app does not get this program's environment.
static func open_arguments(app: String, args: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray(["-W", "-n", "--env", "HOME=" + OS.get_environment("HOME"), app, "--args"])
	out.append_array(args)
	return out


func is_running() -> bool:
	if pid <= 0:
		return false
	if not adopted:
		if OS.is_process_running(pid):
			return true
		# OPEN also complains of a game that ended at once: one that ran has begun its log.
		if not opened or OS.get_process_exit_code(pid) == 0 \
				or FileAccess.get_modified_time(log_path) >= int(_started_unix):
			return false
		# The system would not open it: started as before, it plays at least on this computer.
		opened = false
		pid = OS.create_process(Library.executable(_record), arguments(_record))
		if pid <= 0:
			return false
		_write_note()
		return true
	# Asking the system starts a process: not at every frame.
	if Time.get_ticks_msec() - _asked >= 2000:
		_asked = Time.get_ticks_msec()
		_alive = Procs.runs(pid, _program)
	return _alive


## The exit code of a game that has ended. Nobody says that of an opened one: see crash_report().
func exit_code() -> int:
	return OS.get_process_exit_code(pid) if pid > 0 and not adopted and not opened else 0


## The report macOS wrote about a crash of the opened game that has ended, "" if none (yet: it takes some seconds).
func crash_report(folder: String = OS.get_environment("HOME").path_join(REPORTS)) -> String:
	if not opened:
		return ""
	var name := Library.executable(_record).get_file()
	for file in DirAccess.get_files_at(folder):
		var path := folder.path_join(file)
		if file.begins_with(name + "-2") and file.ends_with(".ips") \
				and FileAccess.get_modified_time(path) >= int(_started_unix):
			return path
	return ""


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
	if not is_running():
		return
	var game := _opened_game()
	OS.kill(game if game > 0 else pid)


## The process of the game that OPEN waits for, found by its log; -1 if the game was not opened by the system.
func _opened_game() -> int:
	if OS.get_name() != "macOS":
		return -1
	var out: Array = []
	OS.execute("/bin/ps", ["-axww", "-o", "pid=,command="], out)
	for line in "".join(out).split("\n", false):
		var id := line.strip_edges().get_slice(" ", 0)
		var command := line.strip_edges().substr(id.length()).strip_edges()
		if "--log-file " + log_path in command and not command.begins_with(OPEN):
			return int(id)
	return -1
