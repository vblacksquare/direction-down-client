extends "res://tests/lib/case.gd"
## Going from page to page is quick: a page is built once and kept, is filled anew only if something has changed, and
## neither reads the frames of the game nor measures folders while the player waits.

var app: App
var shell: Shell


func run() -> void:
	Prefs.set_value("language", "ru")
	Lang.load_all()
	app = App.new()
	var view := SubViewport.new()
	view.size = Vector2i(1280, 720)
	view.gui_embed_subwindows = true
	root.add_child(view)
	view.add_child(app)
	_publish(["mod_a", "mod_b"])
	app.catalogue = ModStore.fetch()
	eq(app.catalogue.mods.size(), 2, "the catalogue")
	shell = Shell.new()
	shell.app = app
	view.add_child(shell)
	await _frames(5)
	await _first_time()
	await _kept()
	await _stale()
	await _catalogue()
	await _sliding()
	await _disk()


## The page is there before its mods, which come one by one after a loader.
func _first_time() -> void:
	var many := range(40).map(func(i: int) -> Dictionary: return _entry("many_%02d" % i))
	var before := app.catalogue
	app.catalogue = {"mods": ModStore.clean(many, ""), "error": "", "source": "index"}
	app.fetching_mods = true  # no answer comes in between
	shell.open("mods")
	var mods := shell.page as ModsPage
	eq(mods._rows.size(), 0, "no mod is made while the page opens")
	check(_loaders() == 1 and mods.is_visible_in_tree(), "it opens with a loader")
	await until(func() -> bool: return mods._rows.size() > 0, 20.0, "the first mods")
	check(mods._strokes.time >= ModsPage.LEAD, "the loader goes on without a blink")
	check(mods._rows.size() < 40, "not all in one frame (%d)" % mods._rows.size())
	eq(_loaders(), 1, "the loader stays while they come")
	await _listed()
	eq(mods._rows.size(), 40, "all have come")
	eq(mods._rows.keys(), app.catalogue.mods.map(func(e: Dictionary) -> String: return e.id), "in their order")
	eq(_loaders(), 0, "and the loader is gone")
	check(mods._side.visible, "the first is told about on the right")
	check(get_viewport_focus() == mods._rows["many_00"], "the focus went to it")
	# What is asked for on the page does not wait, also in the middle of it.
	mods._fill_list(true)
	mods._search.text = "many"
	mods._refilter()
	check(mods._rows.size() == 40 and mods._steps.is_empty(), "a search fills the list at once")
	eq(_loaders(), 0, "with no loader")
	# The very first list of all: asked for, nothing known yet.
	shell.rebuild("home")
	app.catalogue = {"mods": [], "error": "", "source": "none"}
	shell.open("mods")
	await pause_for(0.6)
	eq(_loaders(), 1, "a list that is asked for has a loader too")
	app.catalogue = before
	app.fetching_mods = false
	app.changed.emit()
	await _listed()
	check(_control("m_mod_a") != null, "and the mods come when it is there")
	shell.rebuild("home")


func _kept() -> void:
	var home := shell.page
	shell.open("mods")
	await _quiet()
	await _listed()
	var mods := shell.page
	var card := _control("m_mod_a")
	check(card != null, "a card is there")
	(mods as ModsPage)._search.text = "mod"
	shell.open("home")
	check(shell.page == home, "the first page is the one built before")
	check(home.is_visible_in_tree() and not mods.is_visible_in_tree(), "only the open page is seen")
	await _frames(3)
	shell.open("mods")
	check(shell.page == mods, "and so is the page of the mods")
	check(is_instance_valid(card) and _control("m_mod_a") == card, "with nothing changed its cards stay")
	eq((mods as ModsPage)._search.text, "mod", "the words of the search stay")
	(mods as ModsPage)._search.text = ""
	check(get_viewport_focus() != null and mods.is_ancestor_of(get_viewport_focus()), "the focus is on the open page")
	await _quiet()
	check(is_instance_valid(card) and _control("m_mod_a") == card, "the same list found again leaves the cards")
	shell.rebuild()
	check(shell.page != mods, "after a change of language or size all is built anew")
	await _quiet()
	await _listed()


func _stale() -> void:
	shell.open("home")
	await _frames(2)
	app.catalogue = {"mods": ModStore.clean([_entry("mod_c")], ""), "error": "", "source": "index"}
	app.changed.emit()
	shell.open("mods")
	check(_control("m_mod_c") != null and _control("m_mod_a") == null, "what changed meanwhile is shown at once")
	await _quiet()


func _catalogue() -> void:
	_publish(["mod_a", "mod_b", "mod_d"])
	app.refresh_mods()
	await _quiet()
	check(_control("m_mod_d") != null, "a new list is shown")
	# A picture that comes while another page is open is there on the way back.
	var url := "https://example.com/late.png"
	var entry := _entry("mod_e")
	entry["picture"] = url
	shell.pictures[url] = null
	entry["description"] = "It waits for its picture."
	app.catalogue = {"mods": ModStore.clean([entry], ""), "error": "", "source": "index"}
	app.changed.emit()
	await _frames(2)
	check(_loaders() > 0, "a picture on its way has a loader")
	shell.open("home")
	shell.pictures[url] = ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGB8))
	var mods := shell._pages["mods"] as ModsPage
	var frames: Array = mods._frames.get(url, []).duplicate()
	check(not frames.is_empty(), "a frame waits for the picture")
	mods.show_picture(url)
	check(frames.all(func(f: TextureRect) -> bool: return f.texture == shell.pictures[url]), "and gets it unseen")
	shell.open("mods")
	await _frames(2)
	eq(_loaders(), 0, "with no loader left")
	entry["picture"] = "https://example.com/none.png"
	shell.pictures[entry.picture] = null
	shell.no_picture[entry.picture] = true
	app.catalogue = {"mods": ModStore.clean([entry], ""), "error": "", "source": "index"}
	app.changed.emit()
	check(_control("m_mod_e") != null, "a mod whose picture did not come")
	eq(_loaders(), 0, "does not wait for it")
	# The covers are read in a thread, once for all pages.
	shell.covers.clear()
	shell.fetch_cover("swarm")
	check(shell.covers.has("swarm") and shell.covers["swarm"] == null, "a cover is not waited for")
	await until(func() -> bool: return shell.covers["swarm"] != null, 20.0, "the cover")


## A page left while it slides in comes back to its place.
func _sliding() -> void:
	for name: String in ["versions", "settings", "versions", "home", "versions"]:
		shell.open(name)
		await _frames(2)
	await pause_for(0.6)
	for page: Page in shell._pages.values():
		check(page.position.is_zero_approx() and is_equal_approx(page.modulate.a, 1.0), "%s is in its place" % page)


func _disk() -> void:
	write(ClientConfig.downloads_dir().path_join("x/part"), "0123456789".repeat(500).to_utf8_buffer())
	shell.open("settings")
	var page := shell.page as SettingsPage
	await until(func() -> bool: return int(page._disk.get("downloads", 0)) == 5000, 20.0, "the folders are measured")
	check(not (_control("clean") as Button).disabled, "what is there can be cleaned")


func get_viewport_focus() -> Control:
	return shell.get_viewport().gui_get_focus_owner()


func _loaders() -> int:
	return shell.page.find_children("*", "InkLoader", true, false).filter(func(l: Node) -> bool:
		return not l.is_queued_for_deletion()).size()


## Until the page of the mods has put all of them into the list.
func _listed() -> void:
	var mods := shell.page as ModsPage
	await until(func() -> bool: return mods._loaded and not mods._waiting and mods._steps.is_empty(), 20.0, "the list")
	await _frames(2)


func _quiet() -> void:
	await _frames(2)
	await until(func() -> bool: return not app.fetching_mods and not app.refreshing, 20.0, "the lists")
	await _frames(3)


func _control(name: String) -> Control:
	for c: Node in shell.page.find_children("*", "Control", true, false):
		if str(c.get_meta("key", "")) == name and not c.is_queued_for_deletion():
			return c
	return null


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _publish(ids: Array) -> void:
	write(repo_dir().path_join("index/mods.json"), JSON.stringify(
		{"format": 1, "mods": ids.map(_entry)}).to_utf8_buffer())


func _entry(id: String) -> Dictionary:
	return {"id": id, "name": id.capitalize(), "author": "someone", "tags": ["item"], "description": "A mod.",
		"repo": "someone/" + id, "versions": [{"version": "1.0.0", "url": "https://github.com/a/b.pck",
			"sha256": "0".repeat(64), "date": "2026-12-01"}]}
