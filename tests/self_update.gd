extends "res://tests/lib/case.gd"
## The client's own newer version: offered, installed beside the data, started instead of the old one, and given up
## if it does not come up.

var app: App


func run() -> void:
	publish("0.1.0", 1)
	app = App.new()
	root.add_child(app)
	await app.refresh()
	eq(app.index.client, {}, "no newer client yet")
	publish("1.1.0", 2, {"client": true})
	await app.refresh()
	eq(str(app.index.client.get("version", "")), "1.1.0", "offered in the index")
	eq(app.versions().size(), 1, "it is no version of the game")
	check(SelfUpdate.offered(app.index.client), "newer than this one")
	eq(SelfUpdate.pending(), {}, "not installed")

	await app.install_client_update()
	await until(func() -> bool: return not app.busy(), 60.0, "download")
	eq(app.client_ready, "1.1.0", "ready")
	check(not SelfUpdate.offered(app.index.client), "not offered again")
	eq(str(SelfUpdate.pending().get("version", "")), "1.1.0", "to be started")
	eq(app.records.size(), 0, "not among the games")

	check(SelfUpdate.redirect(), "started")
	var launched := work.path_join("launched.txt")
	await until(func() -> bool: return FileAccess.get_file_as_string(launched).contains("--from-client="), 10.0,
		"the new one ran")
	check(FileAccess.get_file_as_string(launched).contains("--data-dir=" + ClientConfig.data_dir), "with the data")

	# It never came up (no healthy mark): after a few tries the old one stays.
	check(SelfUpdate.redirect(), "once more")
	eq(SelfUpdate.pending(), {}, "given up")
	# One that does come up is started again and again.
	SelfUpdate.use("1.1.0")
	check(SelfUpdate.redirect(), "started")
	root.get_node("Net").args["client-version"] = "1.1.0"
	SelfUpdate.mark_healthy()
	root.get_node("Net").args.erase("client-version")
	eq(str(SelfUpdate.pending().get("version", "")), "1.1.0", "healthy: keeps being started")
	await pause_for(0.3)
