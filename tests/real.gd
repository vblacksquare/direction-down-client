extends "res://tests/lib/case.gd"
## The real game, not a stand-in: an export is published, installed through the client with a mod of the catalogue,
## and started headless. Run with REAL_BUILD=<exported game: a folder or the macOS zip> tools/test.sh real;
## without it the test passes without checking anything.


func run() -> void:
	var net := root.get_node("Net")
	var build := str(net.args.get("real-build", ""))
	if build == "":
		print("skipped: no REAL_BUILD")
		return
	ClientConfig.platform = {"Windows": "windows", "macOS": "macos"}.get(OS.get_name(), "linux")
	var version := "0.1.0"
	var error := ReleaseBuilder.build({"version": version, "out": repo_dir().path_join("v" + version),
		"index": repo_dir().path_join("index"), ClientConfig.platform: build})
	if not eq(error, "", "the release of the real build"):
		return
	var game_root := str(net.args.get("game-root", ""))
	var packs := work.path_join("packs")
	OS.execute(str(net.args.get("godot", "")), ["--headless", "--path", game_root, "--script", "res://tools/pack_mod.gd",
		"--", game_root.path_join("mods_src/example_shock"), packs])
	eq(CatalogueBuilder.build({"packs": packs, "out": repo_dir().path_join("index")}), "", "the catalogue")

	var app := App.new()
	var notices: Array = []
	app.notice.connect(func(key: String, args: Array, kind: String) -> void: notices.append([key, args, kind]))
	root.add_child(app)
	await app.refresh()
	await app.install(version)
	await until(func() -> bool: return not app.busy(), 120.0, "the install")
	eq(app.records.map(func(r: Dictionary) -> String: return r.version), [version], "installed (%s)" % [notices])
	await until(func() -> bool: return not app.fetching_mods, 30.0, "the catalogue")
	await app.install_mod("example_shock")
	check(root.get_node("Mods").find("example_shock") != null, "the mod is installed (%s)" % [notices])

	net.args["game-engine-args"] = "--headless"
	var port := int(str(net.args.get("game-port", "28260")))
	net.args["game-args"] = "--server --port=%d --quit-after-sec=5" % port
	eq(app.play(version), "", "the game starts")
	await until(func() -> bool: return not app.launcher.is_running(), 90.0, "the game ends by itself")
	app.launcher.stop()
	var log_text := FileAccess.get_file_as_string(app.launcher.log_path)
	eq(app.launcher.exit_code(), 0, "exit code")
	check("[server] listening on %d" % port in log_text, "the server of the installed game listens")
	check("example_shock" in log_text.get_slice("[mods] side=server loaded:", 1).get_slice("\n", 0),
		"with the client's mod")
	check(not "SCRIPT ERROR" in log_text, "no script errors in the game")
	for line in log_text.split("\n"):
		if line.begins_with("[mods]") or line.begins_with("[server]") or line.begins_with("ERROR"):
			print("game: " + line)
