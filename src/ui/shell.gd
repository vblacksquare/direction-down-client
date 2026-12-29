class_name Shell
extends Control
## The client's one screen: the game's frames behind, the rail of pages on the left, the page, and over them notes,
## questions and the cover shown while the game runs.

## A frame of `covers` is there.
signal cover_came

const PAGES := ["home", "versions", "mods", "settings"]
const RAIL := 250.0
## The side of the maw and the width of the name at the head of the rail, pixels.
const MARK := 112.0
const NAME := 184.0
## How often a client left open looks for new versions, in milliseconds.
const CHECK_EVERY := 30 * 60 * 1000

var app: App
var background: LiveBackground
var sound: UiSound
var focus_mark: FocusMark
var toasts: Toasts
var page: Page
var current := ""
## Pictures of the catalogue's mods, by address: a texture, or null while it is on its way.
var pictures: Dictionary = {}
## Addresses no picture came from: they stay null in `pictures`.
var no_picture: Dictionary = {}
## Frames of the game that covers are cut from, by name: a texture, or null while it is on its way.
var covers: Dictionary = {}
var gamepad := false

## The pages opened so far, by name. They are kept: to build one takes several frames' time.
var _pages: Dictionary = {}
## Those of them that something has changed for while another page was shown.
var _stale: Dictionary = {}
var _slide: Tween
var _rail: Control
var _nav: Dictionary = {}
var _status: Label
var _download: Control
var _download_words: Button
var _download_bar: InkBar
var _hint: Label
var _host: Control
var _cover: Control
var _quit_after := 0.0
var _checked_at := Time.get_ticks_msec()
## A newer client may have to be offered as soon as nothing else is asked or under way.
var _update_due := false
## What the player was already asked about: once a start is enough, the home page keeps a note.
var _asked_update := ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	UiTheme.install()
	_pad_actions()
	background = LiveBackground.new()
	add_child(background)
	sound = UiSound.new()
	add_child(sound)
	_host = Control.new()
	_host.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_host)
	toasts = Toasts.new()
	add_child(toasts)
	focus_mark = FocusMark.new()
	add_child(focus_mark)
	app.changed.connect(_changed)
	app.checking.connect(func() -> void:
		if page:
			page.tell_checking())
	app.notice.connect(_notice)
	app.game_state.connect(_game_state)
	rebuild()


## Everything built anew: after the language or the size of the text has changed.
func rebuild(to: String = "") -> void:
	TextScale.factor_value = float(Prefs.values.text_scale)
	Kit.calm = bool(Prefs.values.calm)
	UiTheme.apply()
	if _rail:
		remove_child(_rail)
		_rail.queue_free()
	_build_rail()
	var was := to if to != "" else current
	current = ""
	page = null
	for old: Page in _pages.values():
		old.process_mode = Node.PROCESS_MODE_DISABLED
		_host.remove_child(old)
		old.queue_free()
	_pages.clear()
	_stale.clear()
	open(was if was != "" else "home", false)


func open(name: String, animate: bool = true) -> void:
	if name == current:
		return
	current = name
	if page:
		_put_away(page)
	if _pages.has(name):
		page = _pages[name]
		page.process_mode = Node.PROCESS_MODE_INHERIT
		page.show()
		if _stale.has(name):
			page.refresh()
	else:
		match name:
			"versions": page = VersionsPage.new()
			"mods": page = ModsPage.new()
			"settings": page = SettingsPage.new()
			_: page = HomePage.new()
		_pages[name] = page
		_host.add_child(page)
		page.setup(app, self)
	_stale.erase(name)
	page.opened()
	# The frames are seen on the first page; the others cover them with their panels.
	background.dim = 0.0 if name == "home" else 0.45
	for id: String in _nav:
		_mark_nav(_nav[id], id == name)
	_layout()
	if animate:
		_slide = Kit.appear(page, Vector2(36, 0))
	var first := page.first_focus()
	if first:
		first.grab_focus()


## Out of sight until it is opened again, at its place even if it was still sliding in.
func _put_away(old: Page) -> void:
	if _slide:
		_slide.kill()
		_slide = null
	old.position = Vector2.ZERO
	old.modulate.a = 1.0
	old.hide()
	old.process_mode = Node.PROCESS_MODE_DISABLED


## Reads the picture of a mod of the catalogue, once. The page of the mods is told when it is there, or will not be.
func fetch_picture(entry: Dictionary) -> void:
	var url := str(entry.picture)
	if pictures.has(url):
		return
	pictures[url] = null
	var image: Image = await Worker.run(get_tree(), ModStore.picture.bind(entry))
	if image:
		pictures[url] = ImageTexture.create_from_image(image)
	else:
		no_picture[url] = true
	if _pages.has("mods"):
		(_pages["mods"] as ModsPage).show_picture(url)


## Reads a frame of the game for `covers`, once and beside the drawing: unpacking one takes longer than a frame has.
func fetch_cover(which: String) -> void:
	if covers.has(which):
		return
	covers[which] = null
	var path := "res://art/%s.jpg" % which
	ResourceLoader.load_threaded_request(path)
	while ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		await get_tree().process_frame
	covers[which] = ResourceLoader.load_threaded_get(path)
	cover_came.emit()


func _build_rail() -> void:
	_rail = Control.new()
	_rail.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_rail)
	move_child(_rail, _host.get_index())
	var slab := InkPanel.make(Vector4.ZERO, Vector2(0, 30), 4, Vector4(20, 20, 0, 20))
	slab.color = Color(UiStyle.ink, 0.94)
	slab.mouse_filter = Control.MOUSE_FILTER_STOP
	_rail.add_child(slab)
	slab.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 26)
	margin.add_theme_constant_override("margin_right", 30)
	margin.add_theme_constant_override("margin_top", 30)
	margin.add_theme_constant_override("margin_bottom", 22)
	_rail.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var column := Kit.column(2)
	margin.add_child(column)
	column.add_child(_name_of_the_game())
	column.add_theme_constant_override("separation", 0)
	column.add_child(UiTheme.rule())
	column.add_child(Kit.gap(26))
	_nav = {}
	for id: String in PAGES:
		var item := Button.new()
		item.text = Kit.word("CL_NAV_" + id.to_upper()).to_upper()
		item.pressed.connect(open.bind(id))
		item.add_theme_font_size_override("font_size", TextScale.px(30))
		item.alignment = HORIZONTAL_ALIGNMENT_LEFT
		column.add_child(item)
		column.add_child(Kit.gap(4))
		_nav[id] = item
	var quit := Kit.quiet(Kit.word("CL_NAV_QUIT"), _ask_quit, 24)
	column.add_child(Kit.gap(10))
	column.add_child(quit)
	column.add_child(Kit.spacer())
	_download = Kit.column(2)
	_download_words = Kit.quiet("", open.bind("versions"), 18)
	_download_words.clip_text = true
	_download.add_child(_download_words)
	_download_bar = InkBar.new()
	_download.add_child(_download_bar)
	column.add_child(_download)
	column.add_child(Kit.gap(10))
	_hint = Kit.wrapped("", 14, Color(UiStyle.bone, 0.5))
	column.add_child(_hint)
	column.add_child(Kit.gap(6))
	_status = Kit.wrapped("", 14, UiStyle.text_dim)
	column.add_child(_status)
	column.add_child(Kit.text("%s %s" % [Kit.word("CL_CLIENT"), SelfUpdate.own_version()], 14,
		Color(UiStyle.bone, 0.4)))
	_status_line()


## The game's logo as the head of the rail: the maw above its name.
func _name_of_the_game() -> Control:
	var box := Kit.column(2)
	var mark := LogoMark.new()
	mark.custom_minimum_size = Vector2.ONE * MARK
	mark.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(mark)
	var title := LogoTitle.new()
	title.behind = UiStyle.ink
	title.custom_minimum_size = Vector2(NAME, NAME * LogoTitle.ASPECT)
	title.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(title)
	return box


func _mark_nav(b: Button, on: bool) -> void:
	if on:
		var slab := InkBox.make(UiStyle.spirit, Vector2(18, 2), Vector2(6, 8), 2)
		for state in ["normal", "hover", "pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(state, slab)
		for state in ["font_color", "font_focus_color", "font_hover_color", "font_pressed_color"]:
			b.add_theme_color_override(state, UiStyle.ink)
	else:
		UiTheme.entry(b, TextScale.px(30))
		b.add_theme_stylebox_override("hover", InkBox.make(Color(UiStyle.bone, 0.12), Vector2(18, 0), Vector2(6, 8), 2))
		b.add_theme_stylebox_override("pressed", InkBox.make(UiStyle.spirit, Vector2(18, 0), Vector2(6, 8), 2))
		for state in ["font_color", "font_focus_color", "font_hover_color"]:
			b.add_theme_color_override(state, UiStyle.bone)


func _status_line() -> void:
	if app.refreshing:
		_status.text = Kit.word("CL_CHECKING")
		_status.add_theme_color_override("font_color", UiStyle.text_dim)
	elif app.index.error != "":
		_status.text = Kit.word("CL_OFFLINE_SHORT") if app.offline() else Kit.error_text(app.index.error)
		_status.add_theme_color_override("font_color", UiStyle.gold)
	else:
		_status.text = ""


func _layout() -> void:
	var rail := RAIL + (TextScale.px(17) - 17) * 8.0
	_rail.position = Vector2.ZERO
	_rail.size = Vector2(rail, size.y)
	var margin := 30.0 if size.y >= 700 else 20.0
	_host.position = Vector2(rail + margin, margin)
	_host.size = Vector2(size.x - rail - margin * 2.0, size.y - margin * 2.0)
	toasts.size = Vector2(420, size.y - 40)
	toasts.position = Vector2(size.x - 440, 20)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and _rail:
		_layout()


func _process(delta: float) -> void:
	if page:
		page.tick(delta)
		var scroll := page.stick_scroll()
		var push := Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y)
		if scroll and absf(push) > 0.3:
			scroll.scroll_vertical += int(push * 900.0 * delta)
	_show_download()
	if _update_due:
		_offer_update()
	if Time.get_ticks_msec() - _checked_at > CHECK_EVERY and not app.occupied():
		_checked_at = Time.get_ticks_msec()
		app.refresh()
	_hint.text = Kit.word("CL_PAD_HINT") if gamepad else ""
	if _quit_after > 0.0:
		_quit_after -= delta
		if _quit_after <= 0.0 and app.launcher.is_running():
			get_tree().quit()


## A download is seen from every page; the home page shows the chosen version's own.
func _show_download() -> void:
	var on := app.job != null and not (current == "home"
		and (app.job_kind == "client" or app.job_version == app.selected()))
	_download.visible = on
	if not on:
		return
	var state := app.progress()
	var done := float(state.done) / maxf(float(state.total), 1.0)
	var name := (Kit.word("CL_CLIENT") + " " if app.job_kind == "client" else "") + app.job_version
	_download_words.text = ("%s  ·  %d %%" % [name, int(done * 100.0)]).to_upper()
	_download_bar.value = done


## Asked by the player: what was put off is offered again.
func check_updates() -> void:
	_asked_update = ""
	_checked_at = Time.get_ticks_msec()
	app.refresh()


## The window of the client's own update, once for each step of it and never over something else.
func _offer_update() -> void:
	if _cover or _asking() or app.refreshing or app.occupied():
		return
	_update_due = false
	var what := ""
	if app.client_ready != "":
		what = "ready " + app.client_ready
	elif SelfUpdate.offered(app.index.client):
		what = str(app.index.client.version)
	if what != "" and what != _asked_update:
		show_update()


func show_update() -> void:
	if app.client_ready == "" and app.busy():
		app.notice.emit("NOTE_BUSY", [], "info")
		return
	_asked_update = "ready " + app.client_ready if app.client_ready != "" else str(app.index.client.version)
	UpdateWindow.open(self, app)


func _changed() -> void:
	_update_due = true
	if app.client_ready != "" and _updating():
		# Its window tells so itself.
		_asked_update = "ready " + app.client_ready
	_status_line()
	for id: String in _pages:
		if id != current:
			_stale[id] = true
	if page:
		page.refresh()


func _notice(key: String, args: Array, kind: String) -> void:
	if key == "ERR_GAME_CRASHED":
		var lines := str(args[1]) if args.size() > 1 else ""
		Dialog.ask(self, Kit.word("CL_CRASH_TITLE"), Kit.word("ERR_GAME_CRASHED") % [args[0], lines],
			Kit.word("CL_OPEN_LOG"), func() -> void: OS.shell_show_in_file_manager(app.launcher.log_path),
			Kit.word("CL_CLOSE"))
		sound.play("error")
		return
	toasts.say(String(args[0]) if key == "NOTE_TEXT" else Kit.message(key, args), kind)
	if kind == "bad":
		sound.play("error")


# --- The running game -----------------------------------------------------------

func _game_state(running: bool) -> void:
	if _cover:
		_cover.queue_free()
		_cover = null
	# The game gets the machine: the client draws as little as it can.
	OS.low_processor_usage_mode = running
	background.process_mode = Node.PROCESS_MODE_DISABLED if running else Node.PROCESS_MODE_INHERIT
	_quit_after = 0.0
	_update_due = true
	if not running:
		if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_MINIMIZED:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_move_to_foreground()
		var first := page.first_focus() if page else null
		if first:
			first.grab_focus()
		return
	_cover = _make_cover()
	add_child(_cover)
	move_child(_cover, toasts.get_index())
	match str(Prefs.values.on_launch):
		"minimize": DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MINIMIZED)
		# Not at once: a game that fails to start should be seen to fail.
		"quit": _quit_after = 6.0


func _make_cover() -> Control:
	var cover := Control.new()
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := UiTheme.backdrop(0.82)
	cover.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	cover.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var column := Kit.column(12)
	var head := Kit.caption(Kit.word("CL_RUNNING_TITLE"), 62)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(head)
	var sub := Kit.text("%s %s" % [Kit.word("CL_VERSION"), app.launcher.version], 18, UiStyle.spirit)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(sub)
	column.add_child(Kit.gap(14))
	var close := Kit.button(Kit.word("CL_STOP_GAME"), func() -> void:
		Dialog.ask(self, Kit.word("CL_STOP_GAME"), Kit.word("CL_STOP_GAME_ASK"), Kit.word("CL_STOP"),
			app.launcher.stop), 24)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(close)
	center.add_child(column)
	close.grab_focus.call_deferred()
	return cover


func _ask_quit() -> void:
	if app.busy():
		Dialog.ask(self, Kit.word("CL_NAV_QUIT"), Kit.word("CL_QUIT_DOWNLOADING"), Kit.word("CL_NAV_QUIT"),
			get_tree().quit)
	else:
		get_tree().quit()


# --- Keys and the gamepad ---------------------------------------------------------

## Godot's own interface actions take the arrows and the sticks, not the gamepad's A and B.
func _pad_actions() -> void:
	for pair: Array in [["ui_accept", JOY_BUTTON_A], ["ui_cancel", JOY_BUTTON_B]]:
		var event := InputEventJoypadButton.new()
		event.button_index = pair[1]
		event.device = -1
		if not InputMap.action_has_event(pair[0], event):
			InputMap.action_add_event(pair[0], event)


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.5):
		gamepad = true
	elif event is InputEventKey or event is InputEventMouseButton:
		gamepad = false
	# A first press with nothing focused only brings the focus.
	if _cover == null and get_viewport().gui_get_focus_owner() == null and page \
			and (event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down")
			or event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right")
			or event.is_action_pressed("ui_accept")):
		var first := page.first_focus()
		if first:
			first.grab_focus()
			get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if _cover or _asking():
		return
	var step := 0
	if event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_LEFT_SHOULDER: step = -1
			JOY_BUTTON_RIGHT_SHOULDER: step = 1
			JOY_BUTTON_START:
				open("home")
	elif event is InputEventKey and event.pressed and not event.echo and event.ctrl_pressed \
			and event.keycode == KEY_TAB:
		step = -1 if event.shift_pressed else 1
	if step != 0:
		open(PAGES[posmod(PAGES.find(current) + step, PAGES.size())])
		sound.play("click")
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if page.back():
			sound.play("back")
		elif current != "home":
			open("home")
			sound.play("back")


func _updating() -> bool:
	return get_children().any(func(c: Node) -> bool: return c is UpdateWindow and not c.is_queued_for_deletion())


func _asking() -> bool:
	return get_children().any(func(c: Node) -> bool: return c is Dialog and not c.is_queued_for_deletion())
