extends "res://tests/lib/case.gd"
## The client without its screens (App): the list, installing through it, choosing, starting the game with the shared
## mods, noticing that it ended or crashed, keeping a copy of the saves before an older version, deleting.

var app: App
var notices: Array = []


func run() -> void:
	publish("0.1.0", 1)
	publish("0.2.0", 2)
	publish("0.3.0-test1", 3)
	app = App.new()
	app.notice.connect(func(key: String, args: Array, kind: String) -> void: notices.append([key, args, kind]))
	root.add_child(app)
	await app.refresh()
	eq(app.versions().size(), 3, "three versions")
	eq(app.visible_versions().map(func(v: Dictionary) -> String: return v.version), ["0.2.0", "0.1.0"],
		"test versions only when asked for")
	eq(app.selected(), "0.2.0", "the newest stable is chosen")
	Prefs.set_value("show_test", true)
	eq(app.visible_versions().size(), 3, "asked for")
	Prefs.set_value("show_test", false)

	await app.install("0.1.0")
	await until(func() -> bool: return not app.busy(), 60.0, "install")
	eq(app.records.map(func(r: Dictionary) -> String: return r.version), ["0.1.0"], "installed")
	eq(app.selected(), "0.1.0", "what was installed is chosen")
	eq(app.update_available(), "0.2.0", "an update is offered")
	check(notices.any(func(n: Array) -> bool: return n[0] == "NOTE_INSTALLED"), "told")

	# Saves of the game, to be copied before an older version is played after a newer one.
	var saves := Saves.game_dir()
	write_text(saves.path_join("profile.json"), '{"version": 2}')

	await app.install("0.2.0")
	await until(func() -> bool: return not app.busy(), 60.0, "update")
	app.select("0.2.0")
	eq(app.play("0.2.0"), "", "the game starts")
	await until(func() -> bool: return not app.launcher.is_running() and not app._was_running, 20.0, "the game ends")
	var started := FileAccess.get_file_as_string(work.path_join("launched.txt")).split("\n", false)
	check("--mods-dir=" + ClientConfig.mods_dir() in started, "with the shared mods folder")
	check("--mods-cfg=" + ClientConfig.mods_cfg() in started, "and their settings")
	check("--log-file" in started and "--" in started, "a log of its own")
	check(not DirAccess.dir_exists_absolute(ClientConfig.backups_dir()), "no copy needed yet")
	eq(str(Prefs.values.last_played), "0.2.0", "remembered")

	write_text(work.path_join("exit_code.txt"), "3")
	eq(app.play("0.1.0"), "", "the older one starts")
	await until(func() -> bool: return not app._was_running, 20.0, "the game ends")
	check(notices.any(func(n: Array) -> bool: return n[0] == "ERR_GAME_CRASHED" and n[1][0] == 3),
		"a crash is told: %s" % [notices])
	var backups := Array(DirAccess.get_directories_at(ClientConfig.backups_dir()))
	eq(backups.size(), 1, "the saves were copied")
	if backups.size() == 1:
		check(FileAccess.file_exists(ClientConfig.backups_dir().path_join(backups[0]).path_join("profile.json")),
			"the profile among them")
	write_text(work.path_join("exit_code.txt"), "0")

	# A game whose files were cut: said, not started.
	var pack := Library.folder("0.1.0").path_join("direction-down.pck")
	write_text(pack, "cut")
	app.rescan()
	eq(app.play("0.1.0"), "ERR_BROKEN|direction-down.pck", "a damaged install is not started")
	await app.install("0.1.0", true)
	await until(func() -> bool: return not app.busy(), 60.0, "repair")
	eq(Library.missing_file(Library.get_version("0.1.0")), "", "repaired")

	# Pause through the app keeps the part, discard gives it up.
	set_faults({"rate": 1000000})
	app.install("0.3.0-test1")
	await until(func() -> bool: return app.job != null and int(app.job.state().done) > 0, 30.0, "downloading")
	app.pause()
	await until(func() -> bool: return not app.busy(), 30.0, "paused")
	check(Library.has_part("0.3.0-test1"), "the part is kept")
	app.discard("0.3.0-test1")
	check(not Library.has_part("0.3.0-test1"), "given up")
	set_faults({})

	app.remove_version("0.2.0")
	eq(app.records.map(func(r: Dictionary) -> String: return r.version), ["0.1.0"], "removed")
	eq(app.selected(), "0.1.0", "another one is chosen")

	# Without a network the installed version stays playable.
	ClientConfig.web = "http://127.0.0.1:1"
	await app.refresh()
	check(app.offline(), "offline")
	eq(app.index.source, "cache", "the kept list")
	eq(app.play("0.1.0"), "", "and the game starts")
	await until(func() -> bool: return not app._was_running, 20.0, "the game ends")
