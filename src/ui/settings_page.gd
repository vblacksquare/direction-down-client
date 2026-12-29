class_name SettingsPage
extends Page
## The client's own settings, and what takes up the disk. The game keeps its own in its own menu.

var _left: VBoxContainer
var _right: VBoxContainer
var _scroll: ScrollContainer
## What the folders take, bytes; empty until they are first measured.
var _disk: Dictionary = {}
var _measuring := false
var _measure_again := false


func build() -> void:
	var column := Kit.column(10)
	add_child(column)
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.add_child(Kit.caption(Kit.word("CL_NAV_SETTINGS"), 46))
	var both := Kit.row(18)
	_scroll = Kit.scroll(both)
	column.add_child(_scroll)
	_left = Kit.column(10)
	_right = Kit.column(8)
	for part: Array in [[_left, 5], [_right, 9]]:
		var slab := Kit.slab(part[0], Vector4(24, 18, 24, 20), 0.93, part[1])
		slab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slab.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		both.add_child(slab)


func opened() -> void:
	_measure()


func refresh() -> void:
	refill(_left, _fill_look)
	refill(_right, _fill_disk)
	_measure()


## Measures the folders in a thread: on a slow disk it takes long, and the page is not to wait for it.
func _measure() -> void:
	if _measuring:
		_measure_again = true
		return
	_measuring = true
	var found: Dictionary = await Worker.run(get_tree(), _sizes_on_disk)
	_measuring = false
	if found != _disk:
		_disk = found
		refill(_right, _fill_disk)
	if _measure_again:
		_measure_again = false
		_measure()


static func _sizes_on_disk() -> Dictionary:
	return {"versions": Files.size_of(ClientConfig.versions_dir()),
		"downloads": Files.size_of(ClientConfig.downloads_dir()), "mods": Files.size_of(ClientConfig.mods_dir()),
		"other": Files.size_of(ClientConfig.cache_dir()) + Files.size_of(ClientConfig.logs_dir())
			+ Files.size_of(ClientConfig.backups_dir()) + Files.size_of(ClientConfig.client_dir())}


func first_focus() -> Control:
	var found := _controls(_left)
	return null if found.is_empty() else found[0]


func stick_scroll() -> ScrollContainer:
	return _scroll


func _keep(name: String, value: Variant) -> void:
	Prefs.set_value(name, value)
	refresh()


func _fill_look() -> void:
	_left.add_child(Kit.caption(Kit.word("CL_LANGUAGE"), 22))
	var languages := Kit.row(10)
	for code: String in Lang.offered():
		var name := TranslationServer.get_translation_object(code)
		var words := str(name.get_message("LANGUAGE_NAME")) if name else code
		var chip := Kit.chip(words if words != "" else code, code == _locale(), func() -> void:
			Lang.set_language(code)
			shell.rebuild(), 20)
		languages.add_child(key(chip, "lang_" + code))
	_left.add_child(languages)

	_left.add_child(Kit.gap(8))
	_left.add_child(Kit.caption(Kit.word("CL_TEXT_SIZE"), 22))
	var sizes := Kit.row(10)
	for step: float in [0.9, 1.0, 1.15, 1.3]:
		var chip := Kit.chip("%d %%" % roundi(step * 100), is_equal_approx(Prefs.values.text_scale, step),
			func() -> void:
				Prefs.set_value("text_scale", step)
				shell.rebuild(), 20)
		sizes.add_child(key(chip, "size_%d" % roundi(step * 100)))
	_left.add_child(sizes)

	_left.add_child(Kit.gap(8))
	_left.add_child(Kit.caption(Kit.word("CL_SOUND"), 22))
	var volume := HSlider.new()
	volume.max_value = 1.0
	volume.step = 0.1
	volume.value = float(Prefs.values.volume)
	volume.custom_minimum_size = Vector2(240, 24)
	volume.value_changed.connect(func(v: float) -> void: Prefs.set_value("volume", v))
	_left.add_child(key(volume, "volume"))

	_left.add_child(Kit.gap(8))
	_left.add_child(key(_toggle("CL_CALM", bool(Prefs.values.calm), func(on: bool) -> void:
		Prefs.set_value("calm", on)
		Kit.calm = on), "calm"))
	_left.add_child(key(_toggle("CL_SHOW_TEST", bool(Prefs.values.show_test), func(on: bool) -> void:
		_keep("show_test", on)
		app.changed.emit()), "show_test"))

	_left.add_child(Kit.gap(8))
	_left.add_child(Kit.caption(Kit.word("CL_ON_LAUNCH"), 22))
	var launch := HFlowContainer.new()
	launch.add_theme_constant_override("h_separation", 10)
	for mode: String in ["minimize", "stay", "quit"]:
		var chip := Kit.chip(Kit.word("CL_ON_LAUNCH_" + mode.to_upper()), Prefs.values.on_launch == mode,
			func() -> void: _keep("on_launch", mode), 18)
		launch.add_child(key(chip, "launch_" + mode))
	_left.add_child(launch)


func _locale() -> String:
	return TranslationServer.get_locale().get_slice("_", 0)


func _toggle(words: String, on: bool, action: Callable) -> CheckButton:
	var b := CheckButton.new()
	b.text = Kit.word(words)
	b.button_pressed = on
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.toggled.connect(action)
	return b


func _fill_disk() -> void:
	_right.add_child(Kit.caption(Kit.word("CL_DISK"), 22))
	var versions := int(_disk.get("versions", 0))
	var downloads := int(_disk.get("downloads", 0))
	var mods := int(_disk.get("mods", 0))
	var other := int(_disk.get("other", 0))
	for line: Array in [["CL_DISK_VERSIONS", versions], ["CL_DISK_DOWNLOADS", downloads],
			["CL_DISK_MODS", mods], ["CL_DISK_OTHER", other], ["CL_DISK_TOTAL", versions + downloads + mods + other]]:
		var row := Kit.row(10)
		var name := Kit.text(Kit.word(line[0]), 17)
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name)
		row.add_child(Kit.text(Kit.bytes(line[1]) if line[1] > 0 else "—", 17, UiStyle.spirit))
		_right.add_child(row)
	var buttons := HFlowContainer.new()
	buttons.add_theme_constant_override("h_separation", 10)
	buttons.add_theme_constant_override("v_separation", 8)
	var clean := Kit.button(Kit.word("CL_CLEAN"), func() -> void:
		Dialog.ask(shell, Kit.word("CL_CLEAN"), Kit.word("CL_CLEAN_ASK") % Kit.bytes(downloads), Kit.word("CL_CLEAN"),
			func() -> void:
				Files.remove(ClientConfig.downloads_dir())
				app.failures.clear()
				app.changed.emit()), 20)
	clean.disabled = downloads == 0 or app.busy()
	buttons.add_child(key(clean, "clean"))
	buttons.add_child(key(Kit.button(Kit.word("CL_FOLDER"), func() -> void:
		DirAccess.make_dir_recursive_absolute(ClientConfig.data_dir)
		OS.shell_show_in_file_manager(ClientConfig.data_dir), 20), "folder"))
	_right.add_child(buttons)
	_right.add_child(Kit.wrapped(ClientConfig.data_dir, 14, UiStyle.text_dim))

	_right.add_child(Kit.gap(6))
	_right.add_child(UiTheme.rule())
	_right.add_child(Kit.caption(Kit.word("CL_SOURCE"), 22))
	var source := "%s/%s" % [ClientConfig.web, ClientConfig.repo] if ClientConfig.has_repo() else Kit.word("CL_NOT_SET")
	_right.add_child(Kit.wrapped(source, 15, UiStyle.text_dim))
	_right.add_child(Kit.wrapped("%s %s" % [Kit.word("CL_CLIENT"), SelfUpdate.own_version()], 17))
	var check := Kit.button(Kit.word("CL_CHECK_UPDATES"), shell.check_updates, 20)
	check.disabled = app.refreshing
	check.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_right.add_child(key(check, "check"))
