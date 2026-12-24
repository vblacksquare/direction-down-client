extends "res://tests/lib/case.gd"
## What must hold whatever happens: nothing is moved from under a running game, one client at a time, a swap cut short
## comes back, the newest saves are never rotated away, Play stays, and nothing is asked of anyone but GitHub.

var app: App
var notices: Array = []


func run() -> void:
	_addresses()
	_versions()
	_swaps()
	_lock()
	_saves()
	_self_update()
	await _running_game()
	await _play_stays()


func _addresses() -> void:
	var web := ClientConfig.web
	for good: String in ["https://github.com/a/b", "https://api.github.com/repos/a/b",
			"https://objects.githubusercontent.com/x?sig=1", "https://release-assets.githubusercontent.com/x",
			web + "/owner/repo"]:
		check(Http.allowed(good), "asked: " + good)
	for bad: String in ["http://github.com/a/b", "https://example.com/x", "https://github.com.example.com/x",
			"https://example.com?.githubusercontent.com", "https://github.com@example.com/x",
			"https://github.com:8443/x", "ftp://github.com/x", "http://127.0.0.1:9/x"]:
		check(not Http.allowed(bad), "not asked: " + bad)
	var http := Http.new()
	eq(http.fetch("http://example.invalid/x").error, "refused", "and it is said")
	eq(ReleaseIndex.error_of({"error": "refused", "status": 0}), "ERR_ADDRESS", "in words")


func _versions() -> void:
	for bad: String in ["9.0.0/../../x", "..", "1.0.old", "1.0.gone", "1.0.", ""]:
		check(not ReleaseIndex.is_version(bad), "no version: " + bad)
		eq(ReleaseIndex._client({"version": bad, "manifest": "m.json"}, ""), {}, "no such client: " + bad)
	check(ReleaseIndex.is_version("1.2.0-test3"), "a version")


func _swaps() -> void:
	var versions := ClientConfig.versions_dir()
	write_text(versions.path_join("0.5.0.old/install.json"), '{"version": "0.5.0", "files": []}')
	write_text(versions.path_join("0.6.0/run"), "new")
	write_text(versions.path_join("0.6.0.old/run"), "old")
	write_text(versions.path_join("0.7.0.gone/run"), "half removed")
	Library.recover()
	check(FileAccess.file_exists(versions.path_join("0.5.0/install.json")), "a swap cut short comes back")
	eq(FileAccess.get_file_as_string(versions.path_join("0.6.0/run")), "new", "a finished one stays")
	for gone: String in ["0.5.0.old", "0.6.0.old", "0.7.0.gone", "0.7.0"]:
		check(not DirAccess.dir_exists_absolute(versions.path_join(gone)), "nothing left of " + gone)

	# A file gone from staging since it was checked: the install that is there is not replaced.
	write_text(versions.path_join("0.8.0/a"), "A")
	write_text(ClientConfig.downloads_dir().path_join("0.8.0/run"), "R")
	var job := InstallJob.new()
	job.manifest = {"version": "0.8.0"}
	job.platform = "linux"
	job.staging = ClientConfig.downloads_dir().path_join("0.8.0")
	job.target = versions.path_join("0.8.0")
	eq(job._put_in_place({"run": "run"}, [{"path": "a", "size": 1, "sha256": "", "exec": false},
		{"path": "run", "size": 1, "sha256": "", "exec": true}]), "ERR_STAGING|a", "an incomplete folder is not put")
	check(FileAccess.file_exists(versions.path_join("0.8.0/a")), "the whole one stays")
	Files.remove(ClientConfig.versions_dir())
	Files.remove(ClientConfig.downloads_dir())


func _lock() -> void:
	check(ClientLock.take(), "free at first")
	check(ClientLock.take(), "its own")
	ClientLock.release()
	check(not FileAccess.file_exists(ClientLock.path()), "given up")
	var other := OS.create_process("/bin/sleep", ["30"])
	write_text(ClientLock.path(), JSON.stringify({"pid": other, "program": "sleep"}))
	check(not ClientLock.take(), "another that runs holds it")
	ClientLock.release()
	check(FileAccess.file_exists(ClientLock.path()), "and it is not released for it")
	write_text(ClientLock.path(), JSON.stringify({"pid": other, "program": "direction-down-client"}))
	check(ClientLock.take(), "the id given to another program holds nothing")
	OS.kill(other)
	write_text(ClientLock.path(), JSON.stringify({"pid": other, "program": "sleep"}))
	check(ClientLock.take(), "nor does one that has ended")
	ClientLock.release()


func _saves() -> void:
	var profile := Saves.game_dir().path_join("profile.json")
	Prefs.set_value("last_played", "")
	write_text(profile, "by 0.2.0")
	eq(Saves.before_launch("0.2.0"), "", "the first start")
	var first := Saves.before_launch("0.1.0")
	check(first != "", "an older one than the last: copied")
	eq(Saves.before_launch("0.1.0"), "", "the same again: not copied")
	eq(Saves.before_launch("0.2.0"), "", "a newer one: not copied")
	eq(Saves.before_launch("0.1.5"), ClientConfig.backups_dir().path_join(
		DirAccess.get_directories_at(ClientConfig.backups_dir())[-1]), "older than the last: copied")
	# Many more, all from older versions, under names that sort after.
	for i in 12:
		write_text(ClientConfig.backups_dir().path_join("2099-01-01_00-00-%02d_0.1.5_to_0.1.0/profile.json" % i), "old")
	Saves._prune()
	var kept := Array(DirAccess.get_directories_at(ClientConfig.backups_dir()))
	eq(kept.size(), Saves.KEEP, "only so many are kept")
	check(kept.any(func(n: String) -> bool: return "_0.2.0_to_" in n), "and the newest saves among them: %s" % [kept])


func _self_update() -> void:
	var dir := ClientConfig.client_dir()
	for version: String in ["1.1.0", "1.2.0"]:
		write_text(dir.path_join(version + "/run"), "x")
		write_text(dir.path_join(version + "/install.json"), JSON.stringify({"version": version, "run": "run",
			"files": [{"path": "run", "size": 1}]}))
	write_text(dir.path_join("current.json"), '{"version": "1.2.0", "tries": 0, "previous": "1.1.0"}')
	eq(str(SelfUpdate.pending().get("version", "")), "1.2.0", "the new one")
	write_text(dir.path_join("current.json"), '{"version": "1.2.0", "tries": 2, "previous": "1.1.0"}')
	eq(str(SelfUpdate.pending().get("version", "")), "1.1.0", "it never came up: the last that worked")
	write_text(dir.path_join("current.json"), '{"version": "1.1.0", "tries": 0, "failed": "1.2.0"}')
	check(not SelfUpdate.offered({"version": "1.2.0"}), "the failed one is not offered again")
	check(SelfUpdate.offered({"version": "1.3.0"}), "a later one is")
	Files.remove(dir)


func _running_game() -> void:
	_add_mod("sparks", "1.0.0")
	var game := OS.create_process("/bin/sleep", ["60"])
	write_text(ClientConfig.data_dir.path_join("game.json"),
		JSON.stringify({"pid": game, "program": "sleep", "version": "0.2.0"}))
	app = App.new()
	app.notice.connect(func(key: String, args: Array, _kind: String) -> void: notices.append([key, args]))
	root.add_child(app)
	check(app.launcher.is_running() and app.launcher.adopted, "a game started before this client is seen")
	await app.refresh_mods()
	await app.install_mod("sparks")
	var pack := ClientConfig.mods_dir().path_join("sparks.pck")
	check(not FileAccess.file_exists(pack) and FileAccess.file_exists(pack + ".new"), "the pack waits")
	check(notices.any(func(n: Array) -> bool: return n[0] == "NOTE_MOD_WAITS"), "and says so: %s" % [notices])
	eq(ModStore.state(app.catalogue.mods[0]), "waiting", "shown as waiting")
	app.rescan()
	check(not FileAccess.file_exists(pack), "reading the folder does not put it in place")
	OS.kill(game)
	notices.clear()
	await until(func() -> bool: return not app._was_running, 20.0, "the game's end is seen")
	check(FileAccess.file_exists(pack) and not FileAccess.file_exists(pack + ".new"), "put in place after it")
	check(notices.any(func(n: Array) -> bool: return n[0] == "NOTE_MOD_INSTALLED"), "told: %s" % [notices])

	# A game started while the mod downloads.
	_add_mod("sparks", "1.1.0")
	await app.refresh_mods()
	var before := Files.sha256(pack)
	set_faults({"rate": 200000})
	app.install_mod("sparks")
	app.launcher.adopted = false
	app.launcher.pid = OS.create_process("/bin/sleep", ["60"])
	app._was_running = true
	await until(func() -> bool: return app.mod_busy == "", 30.0, "downloaded")
	set_faults({})
	eq(Files.sha256(pack), before, "the pack the game has is left alone")
	check(FileAccess.file_exists(pack + ".new"), "the new one waits")
	notices.clear()
	app.remove_mod("sparks")
	check(FileAccess.file_exists(pack), "nothing is removed from under it")
	check(notices.any(func(n: Array) -> bool: return n[0] == "ERR_IN_USE"), "told")
	OS.kill(app.launcher.pid)
	await until(func() -> bool: return not app._was_running, 20.0, "the second game's end")
	check(Files.sha256(pack) != before, "then the new one")


func _play_stays() -> void:
	publish("0.2.0", 2)
	await app.refresh()
	await app.install("0.2.0")
	await until(func() -> bool: return not app.busy(), 60.0, "installed")
	var view := SubViewport.new()
	view.size = Vector2i(1280, 720)
	root.add_child(view)
	var shell := Shell.new()
	shell.app = app
	view.add_child(shell)
	await pause_for(0.3)
	set_faults({"status": {"manifest.json": 500}})
	await app.install("0.2.0", true)
	await until(func() -> bool: return not app.busy(), 60.0, "the check fails")
	set_faults({})
	check(app.failures.has("0.2.0"), "it failed: %s" % [app.failures])
	await pause_for(0.3)
	var home := shell.page as HomePage
	eq(home._play.text.to_upper(), Kit.word("CL_PLAY").to_upper(), "Play is still there")
	write_text(Library.folder("0.2.0").path_join("direction-down.pck"), "cut")
	app.changed.emit()
	await pause_for(0.2)
	check(home._play.text.to_upper() == Kit.word("CL_REPAIR").to_upper(), "with files missing: repair")


## A mod of the catalogue at this version, the only one in it.
func _add_mod(id: String, version: String) -> void:
	var packs := work.path_join("packs-%d" % Time.get_ticks_usec())
	make_pck(packs.path_join(id + ".pck"), {
		"res://mods/%s/mod.json" % id: JSON.stringify({"id": id, "name": "Sparks", "version": version,
			"api": "1.0"}).to_utf8_buffer(),
		"res://mods/%s/big.bin" % id: noise(600000, version.hash())})
	eq(CatalogueBuilder.build({"packs": packs, "out": repo_dir().path_join("index")}), "", "the catalogue builds")
