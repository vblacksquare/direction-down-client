class_name ModStart
extends RefCounted
## Tells a start that never finished. While mods start, a note on disk says which one is running; a game that hangs
## or crashes leaves it behind, and the next start of the player's game goes without mods and names it. Boot uses
## this before anything else of the game is loaded, so it names no other class.

## Switch (--no-mods): only the base game runs.
const SKIP_ARG := "no-mods"
const FOLDER := "user://mod_start"
## Seconds after which a game that still runs and has not finished starting hangs; younger, it is starting right now.
const HANGING := 60.0

## What the last start stopped in ({"mod", "during", "mods"}), when this one goes without mods because of it.
static var stopped: Dictionary = {}

## This process's note, "" while none is written, and what it holds.
static var _path := ""
static var _note: Dictionary = {}


## Writes down who runs now. kind: "client", "server" (a server of its own) or "local" (the one a client started);
## during: "start" (the mod's script and _mod_init) or the hook. `mod` "" for none in particular.
static func note(kind: String, mod: String, during: String, mods: Array) -> void:
	if _path == "":
		DirAccess.make_dir_recursive_absolute(FOLDER)
		_path = "%s/%s-%d.note" % [FOLDER, kind, OS.get_process_id()]
	if _note.get("mod") == mod and _note.get("during") == during:
		return
	_note = {"mod": mod, "during": during, "mods": mods, "pid": OS.get_process_id(),
		"time": Time.get_unix_time_from_system()}
	var file := FileAccess.open(_path, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(_note))


## Whether this process writes notes.
static func noting() -> bool:
	return _path != ""


## The start finished, or the game was quit on purpose.
static func done() -> void:
	if _path != "":
		DirAccess.remove_absolute(_path)
	_path = ""
	_note = {}


## The note of a start of one of `kinds` that never finished, taken away: {} if there is none.
static func take(kinds: Array) -> Dictionary:
	var out: Dictionary = {}
	if not DirAccess.dir_exists_absolute(FOLDER):
		return out
	for file in DirAccess.get_files_at(FOLDER):
		if file.get_slice("-", 0) not in kinds:
			continue
		var found := _read(FOLDER.path_join(file))
		var pid := int(found.get("pid", 0))
		if _runs(pid) and Time.get_unix_time_from_system() - float(found.get("time", 0.0)) < HANGING:
			continue
		DirAccess.remove_absolute(FOLDER.path_join(file))
		# Of several, the one that names a mod.
		if not found.is_empty() and (out.is_empty() or str(out.get("mod", "")) == ""):
			out = found
	return out


## What the server this client started has got to, if it has not finished starting: {} otherwise.
static func of_local_server(pid: int) -> Dictionary:
	return _read("%s/local-%d.note" % [FOLDER, pid])


static func forget_local_server(pid: int) -> void:
	DirAccess.remove_absolute("%s/local-%d.note" % [FOLDER, pid])


static func _read(path: String) -> Dictionary:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	return data if data is Dictionary else {}


## Whether a process of this computer runs. OS.is_process_running only knows the ones this process started.
static func _runs(pid: int) -> bool:
	if pid <= 0 or pid == OS.get_process_id():
		return false
	if OS.get_name() == "Windows":
		var out: Array = []
		OS.execute("tasklist", ["/FI", "PID eq %d" % pid, "/NH"], out)
		return str(pid) in "".join(out)
	return OS.execute("kill", ["-0", str(pid)]) == 0
