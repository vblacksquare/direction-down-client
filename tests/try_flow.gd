extends "res://tests/lib/case.gd"
## What a player does in the try-out, with the real exports tools/try.sh serves, and no window: install the
## oldest version, add a mod of the catalogue and press Play, update to the newest and play it, go back to the oldest.
## Run by tools/try.sh --check; otherwise it passes without checking anything.

var app: App
var notices: Array = []


func run() -> void:
	var net := root.get_node("Net")
	if not net.args.has("try-check"):
		print("skipped: tools/try.sh --check runs this")
		return
	ClientConfig.platform = {"Windows": "windows", "macOS": "macos"}.get(OS.get_name(), "linux")
	app = App.new()
	app.notice.connect(func(key: String, args: Array, kind: String) -> void: notices.append([key, args, kind]))
	root.add_child(app)
	await app.refresh()
	await until(func() -> bool: return not app.fetching_mods, 60.0, "the lists")
	var all := app.versions()
	if not check(not all.is_empty(), "versions are listed (%s)" % app.index.error):
		return
	var newest: String = all[0].version
	var oldest: String = all[-1].version
	net.args["game-engine-args"] = "--headless"
	net.args["game-args"] = "--quit-after-sec=8"
	await _install(oldest)
	await app.install_mod("example_hook")
	check(root.get_node("Mods").find("example_hook") != null, "a mod of the catalogue is installed (%s)" % [notices])
	app.select(oldest)
	await _play(oldest)
	await _every_mod(newest)
	if newest == oldest:
		return
	eq(app.update_available(), newest, "the newer one is offered")
	await _install(newest)
	eq(app.records.size(), 2, "both versions side by side")
	app.select(newest)
	await _play(newest)
	# Back to the older one: the saves of the newer are copied aside first.
	app.select(oldest)
	eq(app.selected(), oldest, "switched back")
	await _play(oldest)


## Every mod of the catalogue can be had, switched off and on, and the newest game starts with all of them on.
func _every_mod(version: String) -> void:
	var ids: Array = app.catalogue.mods.map(func(entry: Dictionary) -> String: return entry.id)
	var mods := root.get_node("Mods")
	for id: String in ids:
		if mods.find(id) == null:
			await app.install_mod(id)
		var info: ModInfo = mods.find(id)
		if not check(info != null, "%s is installed (%s)" % [id, notices.slice(-1)]):
			continue
		app.set_mod_enabled(id, false)
		check(not info.enabled, "%s can be switched off" % id)
		app.set_mod_enabled(id, true)
		check(info.enabled, "%s can be switched on" % id)
	if version not in app.records.map(func(record: Dictionary) -> String: return record.version):
		await _install(version)
	app.select(version)
	await _play(version)
	var loaded := FileAccess.get_file_as_string(app.launcher.log_path) \
			.get_slice("[mods] side=client loaded:", 1).get_slice("\n", 0)
	for id: String in ids:
		check(id + "@" in loaded, "%s runs in the game" % id)
	print("try: %s ran with %d mods" % [version, ids.size()])


func _play(version: String) -> void:
	eq(app.play(version), "", "%s starts" % version)
	await until(func() -> bool: return not app.launcher.is_running(), 180.0, "the game ends by itself")
	app.launcher.stop()
	var log_text := FileAccess.get_file_as_string(app.launcher.log_path)
	eq(app.launcher.exit_code(), 0, "%s: exit code" % version)
	check("example_hook" in log_text.get_slice("[mods] side=client loaded:", 1).get_slice("\n", 0),
		"%s runs with the mod" % version)
	check(not "SCRIPT ERROR" in log_text, "%s: no script errors" % version)
	var errors := 0
	for line in log_text.split("\n"):
		if line.begins_with("ERROR"):
			errors += 1
			if errors <= 5:
				print("try: %s says: %s" % [version, line])
	print("try: %s started and closed, %d engine errors" % [version, errors])


func _install(version: String) -> void:
	var got := {"received": 0, "total": 0}
	await app.install(version)
	await until(func() -> bool:
		if app.job:
			var state: Dictionary = app.job.state()
			got.received = state.received
			got.total = state.total
		return not app.busy(), 600.0, "installing " + version)
	check(not app.failures.has(version), "%s installs (%s)" % [version, app.failures.get(version, "")])
	print("try: %s installed, %.1f MB of %.1f MB downloaded" % [version, got.received / 1048576.0,
		got.total / 1048576.0])
