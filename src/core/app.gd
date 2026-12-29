class_name App
extends Node
## What the client knows and does, without its screens: the list of versions, what is installed and chosen, the one
## download at a time, the running game, the mods and the client's own update. The screens read it and listen to
## `changed`; the tests drive it headless.

## Something the screens show has changed.
signal changed
## The catalogue of mods is being asked for, or was found as it was: nothing but that is new.
signal checking
## Something to tell the player: a translation key, its values, and "info", "good" or "bad".
signal notice(key: String, args: Array, kind: String)
## The game started (true) or ended (false).
signal game_state(running: bool)
## The newer client has been started: this one is to go.
signal handed_over

## How long the report of a crash is waited for.
const CRASH_REPORT_SECONDS := 6

var index: Dictionary = {"versions": [], "client": {}, "source": "none", "error": "", "fetched": 0}
var records: Array = []
var launcher := Launcher.new()
var catalogue: Dictionary = {"mods": [], "error": "", "source": "none"}
## The download in hand: its job, the version, and "game" or "client".
var job: InstallJob
var job_version := ""
var job_kind := ""
## Why the last download of a version stopped: version -> "ERR_...|values".
var failures: Dictionary = {}
var refreshing := false
var fetching_mods := false
## The mod being installed, "" if none.
var mod_busy := ""
## The client's own newer version is installed and waits for a restart.
var client_ready := ""

var _preparing := ""
var _prepare_stop := false
var _was_running := false
var _speed := 0.0
var _speed_at := 0
var _speed_bytes := 0


func _ready() -> void:
	Lang.load_all()
	index = ReleaseIndex.cached()
	catalogue = ModStore.cached()
	Mods.dir = ClientConfig.mods_dir()
	Mods.cfg_path = ClientConfig.mods_cfg()
	Library.recover()
	Mods.game_runs = launcher.is_running
	_was_running = launcher.adopt()
	rescan()


# --- What there is -------------------------------------------------------------

## The records of the installs and the mods folder, read again.
func rescan() -> void:
	records = Library.installed()
	Mods.scan()
	apply_target()


## Every version known, newest first: of the index, and those installed that it no longer names.
## {"version", "channel", "date", "title", "notes", "mod_api", "manifest", "sizes", "record" ({} if not installed)}.
func versions() -> Array:
	var by_version: Dictionary = {}
	for entry: Dictionary in index.versions:
		by_version[entry.version] = entry.duplicate()
		by_version[entry.version]["record"] = {}
	for record: Dictionary in records:
		if not by_version.has(record.version):
			by_version[record.version] = {"version": record.version, "channel": str(record.get("channel", "stable")),
				"date": str(record.get("date", "")), "title": str(record.get("title", "")),
				"notes": str(record.get("notes", "")), "mod_api": str(record.get("mod_api", "")), "manifest": "",
				"sizes": {}, "record": {}}
		by_version[record.version]["record"] = record
		if str(by_version[record.version].mod_api) == "":
			by_version[record.version]["mod_api"] = str(record.get("mod_api", ""))
	var out := by_version.values()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return VersionOrder.newer(a.version, b.version))
	return out


## Those the list shows: test versions only if asked for, installed ones always.
func visible_versions() -> Array:
	return versions().filter(func(v: Dictionary) -> bool:
		return v.channel == "stable" or bool(Prefs.values.show_test) or not v.record.is_empty())


func entry_of(version: String) -> Dictionary:
	for entry: Dictionary in versions():
		if entry.version == version:
			return entry
	return {}


## The version "Play" starts: the chosen one, else the newest installed, else the newest stable one there is.
func selected() -> String:
	var chosen := str(Prefs.values.selected)
	if chosen != "" and not entry_of(chosen).is_empty():
		return chosen
	for record: Dictionary in records:
		if record.get("channel", "stable") == "stable" or bool(Prefs.values.show_test):
			return record.version
	for entry: Dictionary in versions():
		if entry.channel == "stable":
			return entry.version
	var all := versions()
	return "" if all.is_empty() else str(all[0].version)


func select(version: String) -> void:
	Prefs.set_value("selected", version)
	apply_target()
	changed.emit()


## The mods are judged against the chosen version's API and base game.
func apply_target() -> void:
	var entry := entry_of(selected())
	var api := str(entry.get("mod_api", ""))
	ModRequirements.game_api = api if api != "" else ModRequirements.API_VERSION
	var core := Mods.find(Mods.CORE_ID)
	if core and not entry.is_empty():
		var record: Dictionary = entry.record
		var version := str(record.get("core_version", ""))
		if version != "":
			core.version = version


## The newest installable stable version that is newer than all installed, "" if none.
func update_available() -> String:
	if records.is_empty():
		return ""
	for entry: Dictionary in versions():
		if entry.channel == "stable" or bool(Prefs.values.show_test):
			return entry.version if VersionOrder.newer(entry.version, records[0].version) else ""
	return ""


func refresh() -> void:
	if refreshing:
		return
	refreshing = true
	changed.emit()
	var found: Dictionary = await Worker.run(get_tree(), ReleaseIndex.fetch)
	refreshing = false
	index = found
	apply_target()
	changed.emit()
	refresh_mods()


func offline() -> bool:
	return index.error in ["ERR_OFFLINE", "ERR_INTERRUPTED"]


# --- Downloads -----------------------------------------------------------------

func busy() -> bool:
	return job != null or _preparing != ""


func downloading(version: String) -> bool:
	return _preparing == version or (job != null and job_version == version and job_kind == "game")


## Installs a version, goes on with a stopped download, or repairs an installed one.
func install(version: String, repair: bool = false) -> void:
	if not ClientConfig.has_repo():
		_fail(version, "ERR_NO_ADDRESS")
		return
	var entry := entry_of(version)
	if entry.is_empty() or str(entry.get("manifest", "")) == "":
		_fail(version, "ERR_NOT_FOUND")
		return
	if busy():
		notice.emit("NOTE_BUSY", [], "info")
		return
	# Its files are not moved from under a running game.
	if launcher.is_running() and launcher.version == version:
		notice.emit("ERR_IN_USE", [], "bad")
		return
	_preparing = version
	_prepare_stop = false
	failures.erase(version)
	changed.emit()
	var found: Dictionary = await Worker.run(get_tree(), func() -> Dictionary:
		var http := Http.new()
		var out := Library.fetch_manifest(entry, http)
		http.close()
		return out)
	_preparing = ""
	if _prepare_stop:
		changed.emit()
		return
	if found.error != "":
		_fail(version, found.error)
		return
	_start_job(Library.job(entry, found.manifest, repair), version, "game")


func install_client_update() -> void:
	var entry: Dictionary = index.client
	if entry.is_empty() or busy():
		return
	_preparing = str(entry.version)
	changed.emit()
	var found: Dictionary = await Worker.run(get_tree(), func() -> Dictionary:
		var http := Http.new()
		var out := Library.fetch_manifest(entry, http)
		http.close()
		return out)
	_preparing = ""
	if found.error != "":
		_fail("client", found.error)
		return
	_start_job(SelfUpdate.job(entry, found.manifest), str(entry.version), "client")


## Starts the newer client that was downloaded. False if it did not start.
func restart_into_update() -> bool:
	if not SelfUpdate.redirect(true):
		return false
	handed_over.emit()
	return true


## Whether something is under way that a restart nobody asked for would break off.
func occupied() -> bool:
	return busy() or mod_busy != "" or launcher.is_running()


func _start_job(new_job: InstallJob, version: String, kind: String) -> void:
	job = new_job
	job_version = version
	job_kind = kind
	_speed = 0.0
	_speed_at = Time.get_ticks_msec()
	_speed_bytes = 0
	job.start()
	changed.emit()


## Stops the download; what it has is kept and install() goes on from there.
func pause() -> void:
	if job:
		job.pause()
	elif _preparing != "":
		_prepare_stop = true


## Gives a stopped download up.
func discard(version: String) -> void:
	if not downloading(version):
		Files.remove(Library.staging(version))
		failures.erase(version)
		changed.emit()


## The job's state with "speed" (bytes a second), {} if nothing runs.
func progress() -> Dictionary:
	if job == null:
		return {"phase": "planning", "done": 0, "total": 0, "received": 0, "to_receive": 0, "speed": 0.0,
			"reused": 0, "file": "", "full": false} if _preparing != "" else {}
	var out := job.state()
	out["speed"] = _speed
	return out


func _finish_job() -> void:
	var state := job.state()
	var repair := job.repair
	job.finish()
	var version := job_version
	var kind := job_kind
	job = null
	job_version = ""
	job_kind = ""
	match state.phase:
		"done":
			if kind == "client":
				SelfUpdate.use(version)
				client_ready = version
				notice.emit("NOTE_CLIENT_READY", [version], "good")
			else:
				rescan()
				# What was just installed is what "Play" starts; a repaired one changes nothing.
				if not repair or str(Prefs.values.selected) == "":
					Prefs.set_value("selected", version)
					apply_target()
				notice.emit("NOTE_INSTALLED", [version], "good")
		"failed":
			_fail(version if kind == "game" else "client",
				"|".join(PackedStringArray([state.error] + state.args)))
			return
	changed.emit()


func _fail(version: String, error: String) -> void:
	failures[version] = error
	var parts := error.split("|")
	notice.emit(parts[0], Array(parts.slice(1)), "bad")
	changed.emit()


func remove_version(version: String) -> void:
	if downloading(version) or (launcher.is_running() and launcher.version == version):
		notice.emit("ERR_IN_USE", [], "bad")
		return
	var error := Library.remove(version)
	if error != "":
		notice.emit(error, [], "bad")
	if str(Prefs.values.selected) == version:
		Prefs.set_value("selected", "")
	failures.erase(version)
	rescan()
	changed.emit()


# --- The game ------------------------------------------------------------------

func play(version: String) -> String:
	if downloading(version):
		notice.emit("ERR_IN_USE", [], "bad")
		return "ERR_IN_USE"
	var record := Library.get_version(version)
	if record.is_empty():
		return "ERR_NOT_FOUND"
	var error := launcher.launch(record)
	if error != "":
		var parts := error.split("|")
		notice.emit(parts[0], Array(parts.slice(1)), "bad")
		return error
	_was_running = true
	if Saves.failed:
		notice.emit("NOTE_NO_BACKUP", [], "bad")
	game_state.emit(true)
	changed.emit()
	return ""


func _process(_delta: float) -> void:
	if job:
		var now := Time.get_ticks_msec()
		if now - _speed_at >= 500:
			var received: int = job.state().received
			var rate := (received - _speed_bytes) * 1000.0 / (now - _speed_at)
			_speed = rate if _speed <= 0.0 else lerpf(_speed, rate, 0.4)
			_speed_at = now
			_speed_bytes = received
		if job.is_over():
			_finish_job()
	if _was_running and not launcher.is_running():
		_was_running = false
		var code := launcher.exit_code()
		# A crash soon after the start: say what the log says.
		if code != 0:
			var lines := launcher.errors_in_log()
			notice.emit("ERR_GAME_CRASHED", [code, "\n".join(lines)], "bad")
		elif launcher.opened:
			_look_for_crash()
		# The game has its own menu of mods: it may have changed them. What waited for it to close is put in place.
		var held := ModStore.waiting()
		rescan()
		var placed: Array = held.filter(func(id: String) -> bool: return id not in ModStore.waiting())
		if not placed.is_empty():
			notice.emit("NOTE_MOD_INSTALLED", [_mod_names(placed)], "good")
		game_state.emit(false)
		changed.emit()


## An opened game has no exit code: macOS writes a report of a crash, a little later.
func _look_for_crash() -> void:
	for i in CRASH_REPORT_SECONDS:
		await get_tree().create_timer(1.0).timeout
		if launcher.is_running():
			return
		if launcher.crash_report() != "":
			notice.emit("ERR_GAME_CRASHED", [1, "\n".join(launcher.errors_in_log())], "bad")
			return


func _exit_tree() -> void:
	if job:
		job.pause()
		job.finish()


# --- Mods ----------------------------------------------------------------------

func refresh_mods() -> void:
	if fetching_mods:
		return
	fetching_mods = true
	checking.emit()
	var found: Dictionary = await Worker.run(get_tree(), ModStore.fetch)
	fetching_mods = false
	if found.mods == catalogue.mods:
		# The same list is not shown anew, nor indexed anew for the search.
		catalogue.error = found.error
		catalogue.source = found.source
		checking.emit()
		return
	catalogue = found
	changed.emit()


## Installs or updates a mod of the catalogue, with what it needs.
func install_mod(id: String) -> void:
	if mod_busy != "":
		notice.emit("NOTE_BUSY", [], "info")
		return
	var plan := ModStore.plan(catalogue.mods, id)
	if plan.error != "":
		var parts: PackedStringArray = plan.error.split("|")
		notice.emit(parts[0], Array(parts.slice(1)), "bad")
		return
	mod_busy = id
	changed.emit()
	var error: String = await Worker.run(get_tree(), func() -> String:
		return ModStore.install(plan.items))
	mod_busy = ""
	# Puts what was downloaded in place, unless a game runs by now.
	rescan()
	if error != "":
		var parts := error.split("|")
		notice.emit(parts[0], Array(parts.slice(1)), "bad")
	else:
		Mods.save_config()
		var names: Array = plan.items.map(func(item: Array) -> String: return item[0].name)
		var held := ModStore.waiting()
		if not plan.items.any(func(item: Array) -> bool: return item[0].id in held):
			notice.emit("NOTE_MOD_INSTALLED", [", ".join(names)], "good")
		elif launcher.is_running():
			notice.emit("NOTE_MOD_WAITS", [", ".join(names)], "info")
		else:
			notice.emit("ERR_IN_USE", [], "bad")
	changed.emit()


## "owner/repo" or its address, the way the game's own menu of mods installs one (ModDownloader).
func install_repo(text: String) -> bool:
	if not ClientConfig.has_repo():
		notice.emit("ERR_NO_ADDRESS", [], "bad")
		return false
	var repo := ModDownloader.repo_of(text)
	if repo == "":
		notice.emit("MODS_ERROR_REPO", [], "bad")
		return false
	if mod_busy != "":
		notice.emit("NOTE_BUSY", [], "info")
		return false
	mod_busy = repo
	changed.emit()
	var downloader := ClientModDownloader.new()
	add_child(downloader)
	var result: Dictionary = await downloader.install(repo)
	downloader.queue_free()
	mod_busy = ""
	Mods.save_config()
	rescan()
	for line: String in result.errors:
		notice.emit("NOTE_TEXT", [line], "bad")
	if not result.installed.is_empty():
		var names: Array = result.installed.map(func(m: ModInfo) -> String: return m.name)
		var held := ModStore.waiting()
		var waits: bool = result.installed.any(func(m: ModInfo) -> bool: return m.id in held)
		notice.emit("NOTE_MOD_WAITS" if waits else "NOTE_MOD_INSTALLED", [", ".join(names)],
			"info" if waits else "good")
	changed.emit()
	return result.errors.is_empty()


func remove_mod(id: String) -> void:
	# A running game may have it loaded.
	if launcher.is_running():
		notice.emit("ERR_IN_USE", [], "bad")
		return
	var error := ModStore.remove(id)
	if error != "":
		notice.emit(error, [], "bad")
	rescan()
	Mods.save_config()
	changed.emit()


func set_mod_enabled(id: String, on: bool) -> void:
	var info := Mods.find(id)
	if info == null or id == Mods.CORE_ID:
		return
	info.enabled = on
	Mods.sort_requirements()
	Mods.save_config()
	changed.emit()


## One step up (-1) or down (1) in the load order; the base game stays first.
func move_mod(id: String, step: int) -> void:
	var at := Mods.discovered.find(Mods.find(id))
	var to := at + step
	if at < 1 or to < 1 or to >= Mods.discovered.size():
		return
	var info := Mods.discovered[at]
	Mods.discovered[at] = Mods.discovered[to]
	Mods.discovered[to] = info
	Mods.sort_requirements()
	Mods.save_config()
	changed.emit()


## The names of mods by their ids, for a note.
func _mod_names(ids: Array) -> String:
	return ", ".join(ids.map(func(id: String) -> String:
		var info := Mods.find(id)
		return info.name if info else id))


## Why mods that are switched on would not start in the chosen version: id -> [translation key, values...].
func mod_problems() -> Dictionary:
	return Mods.requirement_problems()
