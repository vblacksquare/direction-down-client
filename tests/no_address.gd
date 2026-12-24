extends "res://tests/lib/case.gd"
## A client with no repository set, as it is shipped: it says so on Play, Versions and Mods, asks nobody for
## anything, and still starts what is installed.


func run() -> void:
	# What is committed: nothing until the owner has a repository, then its full name. A release runs these tests
	# first, so the owner's address must not fail them.
	var shipped := str(JsonFile.read(ClientConfig.FILE).get("repo", "?"))
	ClientConfig.load_all({"repo": shipped, "data-dir": ClientConfig.data_dir, "platform": "linux"})
	check(shipped == "" or ClientConfig.has_repo(), "github.json names no repository or a whole one: '%s'" % shipped)
	for bad: String in ["", "owner", "https://github.com/owner/repo", "owner/repo/more"]:
		ClientConfig.load_all({"repo": bad, "data-dir": ClientConfig.data_dir, "platform": "linux"})
		check(not ClientConfig.has_repo(), "not an address: '%s'" % bad)
	ClientConfig.load_all(root.get_node("Net").args)
	check(ClientConfig.has_repo(), "owner/name is one")

	# Installed while there was an address.
	publish("0.1.0", 1)
	var app := App.new()
	var notices: Array = []
	app.notice.connect(func(key: String, args: Array, kind: String) -> void: notices.append([key, args, kind]))
	root.add_child(app)
	await app.refresh()
	await app.install("0.1.0")
	await until(func() -> bool: return not app.busy() and not app.fetching_mods, 60.0, "install")
	eq(app.records.size(), 1, "installed")
	app.queue_free()

	ClientConfig.repo = ""
	clear_requests()
	app = App.new()
	app.notice.connect(func(key: String, args: Array, kind: String) -> void: notices.append([key, args, kind]))
	root.add_child(app)
	var shell := Shell.new()
	shell.app = app
	root.add_child(shell)
	notices.clear()
	await app.refresh()
	await app.refresh_mods()
	await app.install("0.1.0", true)
	await app.install_client_update()
	check(not await app.install_repo("somebody/mod"), "no mod from a repository either")
	await until(func() -> bool: return not app.busy() and not app.fetching_mods and not app.refreshing, 30.0, "quiet")
	for page: String in ["home", "versions", "mods"]:
		shell.open(page)
		await pause_for(0.3)
		check(_says(shell, Kit.word("CL_NO_ADDRESS")), "the %s page says there is no address" % page)
	eq(requests(), [], "no request at all")
	check(notices.any(func(n: Array) -> bool: return n[0] == "ERR_NO_ADDRESS"), "a refused action says why")
	eq(app.play("0.1.0"), "", "the installed version starts")
	await until(func() -> bool: return not app._was_running, 20.0, "the game ends")

	# Nothing installed either: the first run of a client built without an address.
	app.remove_version("0.1.0")
	shell.open("home")
	await pause_for(0.3)
	check(_says(shell, Kit.word("CL_NO_ADDRESS")), "the first run says it too")
	check(_says(shell, Kit.word("CL_NO_ADDRESS_HEAD").to_upper()), "under a heading")
	eq(requests(), [], "still no request")


func _says(node: Node, words: String) -> bool:
	if node is Label and node.is_visible_in_tree() and words in (node as Label).text:
		return true
	return node.get_children().any(_says.bind(words))
