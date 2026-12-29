class_name VersionsPage
extends Page
## Every version there is: a list on the left, the one pointed at on the right with what can be done with it.

const FILTERS := ["all", "stable", "test"]

var _head: HBoxContainer
var _status: InkPanel
var _list: VBoxContainer
var _list_scroll: ScrollContainer
var _detail: VBoxContainer
var _detail_scroll: ScrollContainer
var _actions: VBoxContainer
var _filter := "all"
var _shown := ""
var _rows: Dictionary = {}
var _progress: Label
var _bar: InkBar


func build() -> void:
	var column := Kit.column(10)
	add_child(column)
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_head = Kit.row(10)
	column.add_child(_head)
	_status = Kit.strip("", 15, Color(UiStyle.bone, 0.9), 900.0)
	column.add_child(_status)

	var body := Kit.row(18)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(body)
	_list = Kit.column(8)
	_list_scroll = Kit.scroll(_list)
	_list_scroll.size_flags_stretch_ratio = 0.42
	body.add_child(_list_scroll)

	var side := Kit.column(10)
	_actions = Kit.column(8)
	side.add_child(_actions)
	side.add_child(UiTheme.rule())
	_detail = Kit.column(8)
	_detail_scroll = Kit.scroll(_detail)
	side.add_child(_detail_scroll)
	var slab := Kit.slab(side, Vector4(26, 18, 16, 16), 0.93, 6)
	slab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slab.size_flags_stretch_ratio = 0.58
	body.add_child(slab)
	_shown = app.selected()


## The chosen version is the one looked at first, each time.
func opened() -> void:
	_fill_status()
	if _rows.has(app.selected()):
		_show(app.selected())


func refresh() -> void:
	refill(_head, _fill_head)
	_fill_status()
	var all := app.visible_versions().filter(func(v: Dictionary) -> bool:
		return _filter == "all" or v.channel == _filter)
	if all.filter(func(v: Dictionary) -> bool: return v.version == _shown).is_empty():
		_shown = "" if all.is_empty() else str(all[0].version)
	refill(_list, _fill_list.bind(all))
	_fill_side()


func first_focus() -> Control:
	if _rows.has(_shown) and is_instance_valid(_rows[_shown]):
		return _rows[_shown]
	return _head.get_child(1) as Control if _head.get_child_count() > 1 else null


func stick_scroll() -> ScrollContainer:
	return _detail_scroll


func tick(_delta: float) -> void:
	if app.job == null and not app.busy():
		return
	var state := app.progress()
	if state.is_empty() or app.job_kind == "client":
		return
	var done := float(state.done) / maxf(float(state.total), 1.0)
	if _bar and is_instance_valid(_bar):
		_bar.value = done
		_progress.text = HomePage.progress_line(state)
	for version: String in _rows:
		if app.downloading(version) and is_instance_valid(_rows[version]):
			var row_bar: InkBar = _rows[version].get_meta("bar", null)
			if row_bar:
				row_bar.value = done


func _fill_head() -> void:
	var title := Kit.caption(Kit.word("CL_NAV_VERSIONS"), 46)
	_head.add_child(title)
	_head.add_child(Kit.spacer())
	for id: String in FILTERS:
		var chip := Kit.chip(Kit.word("CL_FILTER_" + id.to_upper()), id == _filter, func() -> void:
			_filter = id
			refresh(), 20)
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_head.add_child(key(chip, "filter_" + id))
	var reload := Kit.button(Kit.word("CL_CHECK"), shell.check_updates, 20)
	reload.disabled = app.refreshing or not ClientConfig.has_repo()
	reload.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_head.add_child(key(reload, "reload"))


func _fill_status() -> void:
	var parts := PackedStringArray()
	if not ClientConfig.has_repo():
		parts.append(Kit.word("CL_NO_ADDRESS"))
	elif app.refreshing:
		parts.append(Kit.word("CL_CHECKING"))
	elif app.index.error != "":
		parts.append(Kit.error_text(app.index.error))
		parts.append(Kit.word("CL_SHOWING_SAVED"))
	elif int(app.index.fetched) > 0:
		parts.append(Kit.word("CL_CHECKED") % ago(int(app.index.fetched)))
	var taken := 0
	for record: Dictionary in app.records:
		taken += _size_of(record.version)
	if taken > 0:
		parts.append(Kit.word("CL_TAKEN") % Kit.bytes(taken))
	var warn: bool = not ClientConfig.has_repo() or (app.index.error != "" and not app.refreshing)
	Kit.restrip(_status, "  ·  ".join(parts), UiStyle.gold if warn else Color(UiStyle.bone, 0.9))


static func ago(when: int) -> String:
	var seconds := int(Time.get_unix_time_from_system()) - when
	if seconds < 90:
		return Kit.word("CL_JUST_NOW")
	if seconds < 5400:
		return Kit.word("CL_MINUTES_AGO") % (seconds / 60)
	if seconds < 36 * 3600:
		return Kit.word("CL_HOURS_AGO") % (seconds / 3600)
	return Kit.word("CL_DAYS_AGO") % (seconds / 86400)


## What an installed version takes, by its record: its folder need not be walked.
func _size_of(version: String) -> int:
	var total := 0
	for record: Dictionary in app.records:
		if record.version == version:
			for file: Variant in record.files:
				total += int(file.size)
	return total


func _fill_list(all: Array) -> void:
	_rows = {}
	if all.is_empty():
		_list.add_child(Kit.strip(Kit.word("CL_NO_VERSIONS"), 17))
		return
	for entry: Dictionary in all:
		var row := _row(entry)
		_rows[entry.version] = row
		_list.add_child(key(row, "v_" + str(entry.version)))


func _row(entry: Dictionary) -> Button:
	var version := str(entry.version)
	var card := Button.new()
	Kit.card(card)
	card.custom_minimum_size = Vector2(0, TextScale.px(68))
	card.clip_contents = true
	card.pressed.connect(_show.bind(version))
	card.focus_entered.connect(_show.bind(version))
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	card.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var row := Kit.row(10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(row)
	var words := Kit.column(0)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(words)
	var number := Kit.caption(version, 30)
	number.clip_text = true
	number.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	words.add_child(number)
	var line := Kit.row(8)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if entry.channel == "test":
		line.add_child(Kit.tag(Kit.word("CL_TEST"), UiStyle.gold, UiStyle.ink))
	var under := Kit.text(str(entry.title) if entry.title != "" else Kit.date(entry.date), 14, UiStyle.text_dim)
	under.clip_text = true
	under.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	under.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(under)
	words.add_child(line)

	var state := Kit.column(2)
	state.mouse_filter = Control.MOUSE_FILTER_IGNORE
	state.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(state)
	var mark: Control = null
	if app.downloading(version):
		var bar := InkBar.new()
		bar.custom_minimum_size = Vector2(90, 12)
		card.set_meta("bar", bar)
		mark = bar
	elif not entry.record.is_empty():
		var chosen := app.selected() == version
		mark = Kit.tag(Kit.word("CL_CHOSEN" if chosen else "CL_INSTALLED"),
			UiStyle.spirit if chosen else Color(UiStyle.bone, 0.85), UiStyle.ink)
	elif Library.has_part(version):
		mark = Kit.tag(Kit.word("CL_PAUSED"), Color(UiStyle.bone, 0.25))
	else:
		var size_bytes := int(entry.sizes.get(ClientConfig.platform, 0))
		mark = Kit.text(Kit.bytes(size_bytes) if size_bytes > 0 else "", 14, UiStyle.text_dim)
	mark.size_flags_horizontal = Control.SIZE_SHRINK_END
	state.add_child(mark)
	# The one shown on the right is marked by a stroke of the ghostly blue at its edge.
	var edge := InkPanel.make()
	edge.color = UiStyle.spirit
	edge.rough = 1.2
	edge.visible = version == _shown
	card.add_child(edge)
	edge.position = Vector2(4, 8)
	edge.size = Vector2(5, TextScale.px(68) - 16)
	card.set_meta("edge", edge)
	return card


func _show(version: String) -> void:
	if version == _shown:
		return
	_shown = version
	for other: String in _rows:
		(_rows[other].get_meta("edge") as Control).visible = other == version
	_fill_side()
	to_top(_detail_scroll)


func _fill_side() -> void:
	refill(_actions, _fill_actions)
	refill(_detail, _fill_notes)


func _fill_actions() -> void:
	_bar = null
	_progress = null
	var entry := app.entry_of(_shown) if _shown != "" else {}
	if entry.is_empty():
		return
	var version := _shown
	var installed: bool = not entry.record.is_empty()

	var head := Kit.row(12)
	head.add_child(Kit.caption(version, 54))
	if entry.channel == "test":
		head.add_child(Kit.tag(Kit.word("CL_TEST"), UiStyle.gold, UiStyle.ink))
	_actions.add_child(head)
	if entry.title != "":
		_actions.add_child(Kit.wrapped(str(entry.title), 20))

	var facts := PackedStringArray()
	if entry.date != "":
		facts.append(Kit.date(entry.date))
	var size_bytes := int(entry.sizes.get(ClientConfig.platform, 0))
	if installed:
		facts.append(Kit.word("CL_ON_DISK") % Kit.bytes(_size_of(version)))
	elif size_bytes > 0:
		facts.append(Kit.word("CL_SIZE_PARTS" if not app.records.is_empty() else "CL_SIZE") % Kit.bytes(size_bytes))
	if str(entry.mod_api) != "":
		facts.append("API " + str(entry.mod_api))
	_actions.add_child(Kit.wrapped("  ·  ".join(facts), 15, UiStyle.text_dim))

	if app.downloading(version):
		_progress = Kit.wrapped(HomePage.progress_line(app.progress()), 16, UiStyle.spirit)
		_actions.add_child(_progress)
		_bar = InkBar.new()
		_actions.add_child(_bar)
	elif app.failures.has(version):
		_actions.add_child(Kit.wrapped(Kit.error_text(app.failures[version]), 16, UiStyle.blood.lightened(0.25)))
	elif not installed and Library.has_part(version):
		_actions.add_child(Kit.wrapped(Kit.word("CL_PAUSED_HINT"), 16, UiStyle.text_dim))

	var buttons := HFlowContainer.new()
	buttons.add_theme_constant_override("h_separation", 10)
	buttons.add_theme_constant_override("v_separation", 8)
	_actions.add_child(buttons)
	if app.downloading(version):
		buttons.add_child(key(Kit.primary(Kit.word("CL_PAUSE"), app.pause, 28), "main"))
	elif installed:
		var play := Kit.primary(Kit.word("CL_PLAY"), func() -> void:
			app.select(version)
			app.play(version), 28)
		play.disabled = app.launcher.is_running()
		buttons.add_child(key(play, "main"))
		if app.selected() != version:
			buttons.add_child(key(Kit.button(Kit.word("CL_CHOOSE"), app.select.bind(version), 22), "choose"))
		var files := HFlowContainer.new()
		files.add_theme_constant_override("h_separation", 4)
		var verify := Kit.quiet(Kit.word("CL_VERIFY"), func() -> void: app.install(version, true), 18)
		verify.disabled = str(entry.manifest) == "" or app.busy() \
			or (app.launcher.is_running() and app.launcher.version == version)
		verify.tooltip_text = Kit.word("CL_VERIFY_HINT")
		files.add_child(key(verify, "verify"))
		files.add_child(key(Kit.quiet(Kit.word("CL_FOLDER"), func() -> void:
			OS.shell_show_in_file_manager(Library.folder(version)), 18), "folder"))
		files.add_child(key(Kit.quiet(Kit.word("CL_DELETE"), _ask_delete.bind(version), 18), "delete"))
		_actions.add_child(files)
	else:
		var part := Library.has_part(version)
		var install := Kit.primary(Kit.word("CL_RESUME" if part else "CL_RETRY" if app.failures.has(version)
			else "CL_INSTALL"), func() -> void: app.install(version), 28)
		install.disabled = app.busy()
		buttons.add_child(key(install, "main"))
		if part:
			buttons.add_child(key(Kit.button(Kit.word("CL_DISCARD"), app.discard.bind(version), 22), "discard"))
		if app.busy():
			buttons.add_child(Kit.text(Kit.word("CL_ONE_AT_A_TIME"), 15, UiStyle.text_dim))


func _ask_delete(version: String) -> void:
	Dialog.ask(shell, Kit.word("CL_DELETE_TITLE") % version,
		Kit.word("CL_DELETE_ASK") % Kit.bytes(_size_of(version)), Kit.word("CL_DELETE"),
		app.remove_version.bind(version))


func _fill_notes() -> void:
	var entry := app.entry_of(_shown) if _shown != "" else {}
	if entry.is_empty():
		return
	var notes := Kit.notes(str(entry.notes), str(entry.title))
	_detail.add_child(Kit.rich(notes, 16) if notes != "" else
		Kit.wrapped(Kit.word("CL_NO_NOTES"), 16, UiStyle.text_dim))
