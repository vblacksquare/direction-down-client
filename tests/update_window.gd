extends "res://tests/lib/case.gd"
## The window that offers the client's newer version: it comes up by itself, once, over nothing else, downloads the
## client and restarts into it.

var app: App
var shell: Shell
var gone := 0


func run() -> void:
	publish("0.1.0", 1)
	Lang.load_all()
	app = App.new()
	root.add_child(app)
	app.handed_over.connect(func() -> void: gone += 1)
	shell = Shell.new()
	shell.app = app
	root.add_child(shell)
	await _refresh()
	eq(_window(), null, "nothing newer, no window")

	publish("1.1.0", 2, {"client": true, "notes": "- A **new** thing"})
	var question := Dialog.ask(shell, "?", "?", "yes", func() -> void: pass)
	await _refresh()
	eq(_window(), null, "not over another question")
	question.close()
	await pause_for(0.2)
	if not check(_window() != null, "offered once the question is answered"):
		return
	eq([_window().step, _window().version], ["offer", "1.1.0"], "what is offered")
	_window().close()
	await _refresh()
	eq(_window(), null, "put off: not asked again by itself")
	shell.check_updates()
	await until(func() -> bool: return _window() != null, 20.0, "asked for: offered again")

	# A download that fails says so, and can be tried again.
	set_faults({"status": {"manifest.json": 500}})
	_window().start()
	await until(func() -> bool: return _window().step == "failed", 60.0, "a failed download")
	set_faults({})
	_window().start()
	await until(func() -> bool: return gone > 0, 60.0, "downloaded and restarted")
	eq(app.client_ready, "1.1.0", "it is the new one")
	var launched := work.path_join("launched.txt")
	await until(func() -> bool: return FileAccess.get_file_as_string(launched).contains("--from-client="), 10.0,
		"the new one ran")
	ClientLock.take()

	# Put away while it downloads: the restart is asked for, not done.
	publish("1.2.0", 3, {"client": true})
	_window().close()
	app.client_ready = ""
	await _refresh()
	await until(func() -> bool: return _window() != null, 20.0, "the next one is offered")
	set_faults({"rate": 2_000_000})
	_window().start()
	_window().close()
	await until(func() -> bool: return app.client_ready == "1.2.0", 60.0, "downloaded out of sight")
	set_faults({})
	await until(func() -> bool: return _window() != null, 5.0, "the restart is asked for")
	eq([_window().step, gone], ["ready", 1], "and not done")
	_window().close()
	await _refresh()
	eq(_window(), null, "put off as well")

	_first_start()


## The first start of a newer client says that it is one, once.
func _first_start() -> void:
	Prefs.set_value("last_client", "")
	check(not SelfUpdate.just_updated(), "a first client is no update")
	check(not SelfUpdate.just_updated(), "nor the same one again")
	root.get_node("Net").args["client-version"] = "1.1.0"
	check(SelfUpdate.just_updated(), "a newer one is")
	check(not SelfUpdate.just_updated(), "said once")
	root.get_node("Net").args.erase("client-version")
	check(not SelfUpdate.just_updated(), "back to an older one is none")


func _refresh() -> void:
	app.refresh()
	await until(func() -> bool: return not app.refreshing and not app.fetching_mods, 20.0, "lists")
	await pause_for(0.2)


func _window() -> UpdateWindow:
	for child in shell.get_children():
		if child is UpdateWindow and not child.is_queued_for_deletion():
			return child
	return null
