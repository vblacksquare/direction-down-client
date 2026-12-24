extends "res://tests/lib/case.gd"
## The lists stay where the player scrolled them: choosing a mod, switching it on or off, a list that is filled anew.

const MODS := 40

var app: App
var shell: Shell
var page: Page


func run() -> void:
	Prefs.set_value("language", "ru")
	Lang.load_all()
	for i in MODS:
		_install("mod_%02d" % i)
	app = App.new()
	var view := SubViewport.new()
	view.size = Vector2i(1280, 720)
	view.gui_embed_subwindows = true
	root.add_child(view)
	view.add_child(app)
	shell = Shell.new()
	shell.app = app
	view.add_child(shell)
	await _frames(5)
	shell.open("mods")
	await _frames(5)
	page = shell.page
	app.catalogue.mods = ModStore.clean(range(MODS).map(func(i: int) -> Dictionary: return _entry("mod_%02d" % i)), "")
	await _tab("installed")
	await _installed()
	await _tab("catalogue")
	await _catalogue()


func _installed() -> void:
	var list: ScrollContainer = page._grid_scroll
	var at := await _scroll_to("i_mod_30")
	(_control("i_mod_30") as Button).grab_focus()
	await _frames(6)
	eq(page._shown, "mod_30", "chosen")
	eq(list.scroll_vertical, at, "choosing a mod leaves the list")
	var toggle := _control("on_mod_30") as CheckButton
	toggle.grab_focus()
	toggle.button_pressed = not toggle.button_pressed
	for frame in 8:
		await _frames(1)
		eq(list.scroll_vertical, at, "switching it leaves the list, frame %d" % frame)
	check(_control("on_mod_30").has_focus(), "and the switch keeps the focus")
	page.refresh()
	page.refresh()
	await _frames(6)
	eq(list.scroll_vertical, at, "filled twice in one frame")
	_control("move1_mod_30").grab_focus()
	for i in 8:
		(_control("move1_mod_30") as Button).pressed.emit()
		await _frames(5)
	var arrow := _control("move1_mod_30")
	check(arrow.has_focus(), "the arrow of the moved mod keeps the focus")
	check(list.get_global_rect().encloses(arrow.get_global_rect()), "a mod moved out of sight is followed")


func _catalogue() -> void:
	var list: ScrollContainer = page._grid_scroll
	var at := await _scroll_to("m_mod_20")
	(_control("m_mod_20") as Button).grab_focus()
	await _frames(6)
	eq(page._shown, "mod_20", "chosen in the catalogue")
	eq(list.scroll_vertical, at, "choosing a card leaves the list")
	page.refresh()
	for frame in 8:
		await _frames(1)
		eq(list.scroll_vertical, at, "filled anew, frame %d" % frame)
	# Not in sight: what is far above does not pull the list to itself.
	list.scroll_vertical = 0
	await _frames(2)
	page.refresh()
	await _frames(6)
	eq(list.scroll_vertical, 0, "a chosen card out of sight does not pull the list")
	await _scroll_to("m_mod_20")
	page._refilter()
	await _frames(6)
	eq(list.scroll_vertical, 0, "a new filter shows the list from its top")


func _tab(id: String) -> void:
	(_control("tab_" + id) as BaseButton).pressed.emit()
	await _frames(6)
	eq(page._grid_scroll.scroll_vertical, 0, id + " starts at its top")


func _scroll_to(name: String) -> int:
	var list: ScrollContainer = page._grid_scroll
	var c := _control(name)
	if not check(c != null, name + " is in the list"):
		return -1
	list.scroll_vertical = int(c.global_position.y - list.global_position.y) + list.scroll_vertical - 120
	await _frames(3)
	check(list.scroll_vertical > 300, "%s is far down (%d)" % [name, list.scroll_vertical])
	return list.scroll_vertical


func _control(name: String) -> Control:
	for c: Node in page.find_children("*", "Control", true, false):
		if str(c.get_meta("key", "")) == name and not c.is_queued_for_deletion():
			return c
	return null


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _entry(id: String) -> Dictionary:
	return {"id": id, "name": id.capitalize(), "author": "someone", "tags": ["item"], "description": "A mod.",
		"repo": "someone/" + id, "versions": [{"version": "1.0.0", "url": "https://github.com/a/b.pck",
			"sha256": "0".repeat(64), "date": "2026-12-01"}]}


func _install(id: String) -> void:
	make_pck(ClientConfig.mods_dir().path_join(id + ".pck"), {"res://mods/%s/mod.json" % id: JSON.stringify(
		{"id": id, "name": id.capitalize(), "version": "1.0.0", "author": "someone"}).to_utf8_buffer()})
