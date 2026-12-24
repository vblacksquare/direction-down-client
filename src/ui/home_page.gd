class_name HomePage
extends Page
## The first page: the chosen version and one large button, what is new in it, and what needs attention.

## The news panel starts some 600 px to the right of the column: words wider than this run under it.
const STRIP_MOST := 560.0

var _banner: VBoxContainer
var _cluster: VBoxContainer
var _news: VBoxContainer
var _news_slab: Control
var _scroll: ScrollContainer
var _play: Button
var _bar: InkBar
var _progress_strip: InkPanel
var _client_bar: InkBar
var _news_of := "-"


func build() -> void:
	_banner = Kit.column(8)
	add_child(_banner)
	_cluster = Kit.column(8)
	add_child(_cluster)
	_news = Kit.column(8)
	var holder := Kit.column(8)
	holder.add_child(Kit.caption(Kit.word("CL_NEWS"), 30))
	holder.add_child(UiTheme.rule())
	_scroll = Kit.scroll(_news)
	holder.add_child(_scroll)
	_news_slab = Kit.slab(holder, Vector4(24, 16, 14, 16), 0.9, 6)
	add_child(_news_slab)
	resized.connect(_layout)
	_layout()


func _layout() -> void:
	var news := clampf(size.x * 0.38, 330.0, 480.0)
	var top := 96.0
	_news_slab.position = Vector2(size.x - news, top)
	_news_slab.size = Vector2(news, size.y - top)
	_banner.size = Vector2(minf(size.x, 700.0), 0)
	_banner.position = Vector2(size.x - _banner.size.x, 0)
	var wide := size.x - news - 40.0
	_cluster.size = Vector2(wide, 0)
	_cluster.reset_size()
	_cluster.size.x = wide
	_cluster.position = Vector2(0, size.y - _cluster.size.y)


func refresh() -> void:
	refill(_banner, _fill_banner)
	refill(_cluster, _fill_cluster)
	_fill_news()
	_layout.call_deferred()


func first_focus() -> Control:
	return _play if _play and is_instance_valid(_play) and not _play.disabled else null


func stick_scroll() -> ScrollContainer:
	return _scroll


func tick(_delta: float) -> void:
	_cluster.position.y = size.y - _cluster.size.y
	if app.job == null and not app.busy():
		return
	var state := app.progress()
	if state.is_empty():
		return
	var bar := _client_bar if app.job_kind == "client" else _bar
	if bar and is_instance_valid(bar):
		bar.value = float(state.done) / maxf(float(state.total), 1.0)
	if _progress_strip and is_instance_valid(_progress_strip) and app.job_kind != "client":
		Kit.restrip(_progress_strip, progress_line(state), UiStyle.spirit)


## "Скачивание · 45 % · 80 из 176 МБ · 12 МБ/с · ещё 0:08".
static func progress_line(state: Dictionary) -> String:
	var parts := PackedStringArray([Kit.word("CL_PHASE_" + str(state.phase).to_upper())])
	if state.total > 0:
		parts.append("%d %%" % int(100.0 * state.done / state.total))
	if state.phase == "downloading" and state.to_receive > 0:
		parts.append(Kit.word("CL_OF") % [Kit.bytes(state.received), Kit.bytes(state.to_receive)])
		if state.speed > 1024.0:
			parts.append("%s/%s" % [Kit.bytes(int(state.speed)), Kit.word("CL_SEC")])
			parts.append(Kit.word("CL_LEFT") % Kit.duration((state.to_receive - state.received) / state.speed))
	return "  ·  ".join(parts)


func _fill_banner() -> void:
	_client_bar = null
	# With nothing installed the middle of the page says it instead.
	if not ClientConfig.has_repo() and app.selected() != "":
		var words := Kit.wrapped(Kit.word("CL_NO_ADDRESS"), 16, UiStyle.gold)
		words.custom_minimum_size = Vector2(360, 0)
		_banner.add_child(Kit.slab(words, Vector4(18, 10, 18, 12), 0.94, 8))
	var client: Dictionary = app.index.client
	if app.client_ready != "":
		_banner.add_child(_note(Kit.word("CL_CLIENT_READY") % app.client_ready, Kit.word("CL_RESTART"),
			func() -> void:
				if SelfUpdate.redirect(true):
					get_tree().quit()))
	elif app.job_kind == "client":
		var column := Kit.column(4)
		column.add_child(Kit.text(Kit.word("CL_CLIENT_LOADING") % app.job_version, 16))
		_client_bar = InkBar.new()
		column.add_child(_client_bar)
		_banner.add_child(Kit.slab(column, Vector4(18, 10, 18, 12), 0.94, 8))
	elif SelfUpdate.offered(client):
		_banner.add_child(_note(Kit.word("CL_CLIENT_NEW") % client.version, Kit.word("CL_UPDATE"),
			func() -> void: app.install_client_update()))
	var newer := app.update_available()
	if newer != "" and not app.downloading(newer) and not Library.has_part(newer):
		_banner.add_child(_note(Kit.word("CL_GAME_NEW") % newer, Kit.word("CL_UPDATE"),
			func() -> void: app.install(newer)))


func _note(words: String, action: String, act: Callable) -> Control:
	var row := Kit.row(16)
	var label := Kit.wrapped(words, 17)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)
	var button := Kit.primary(action, act, 20)
	button.custom_minimum_size = Vector2(0, 34)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(key(button, "note_" + action))
	return Kit.slab(row, Vector4(20, 8, 14, 8), 0.94, 8)


func _fill_cluster() -> void:
	_play = null
	_bar = null
	_progress_strip = null
	var version := app.selected()
	if version == "":
		_fill_nothing()
		return
	var entry := app.entry_of(version)
	var installed: bool = not entry.record.is_empty()

	var head := Kit.row(10)
	head.add_child(Kit.caption("%s %s" % [Kit.word("CL_VERSION"), version], 40))
	if entry.channel == "test":
		head.add_child(Kit.tag(Kit.word("CL_TEST"), UiStyle.gold, UiStyle.ink))
	_cluster.add_child(head)
	var facts := PackedStringArray()
	if entry.title != "":
		facts.append(str(entry.title))
	if entry.date != "":
		facts.append(Kit.date(entry.date))
	if not facts.is_empty():
		_cluster.add_child(Kit.strip("  ·  ".join(facts), 17, Color(UiStyle.bone, 0.9), STRIP_MOST))

	if installed:
		_mod_warning()

	var action := ""
	var act := Callable()
	var under := ""
	var bad := false
	var running := app.launcher.is_running()
	# What failed around an installed version does not take its button away, while its files are all there.
	var whole: bool = installed and Library.missing_file(entry.record) == ""
	if app.downloading(version):
		action = Kit.word("CL_PAUSE")
		act = app.pause
		_progress_strip = Kit.strip(progress_line(app.progress()), 16, UiStyle.spirit, STRIP_MOST)
		_bar = InkBar.new()
		_bar.custom_minimum_size = Vector2(0, 16)
	elif app.failures.has(version) and not whole:
		action = Kit.word("CL_REPAIR" if installed else "CL_RETRY")
		act = func() -> void: app.install(version, installed)
		under = Kit.error_text(app.failures[version])
		bad = true
	elif installed:
		action = Kit.word("CL_RUNNING") if running else Kit.word("CL_PLAY")
		act = _start.bind(version)
		if app.failures.has(version):
			under = Kit.word("CL_CHECK_FAILED") % Kit.error_text(app.failures[version])
			bad = true
	elif Library.has_part(version):
		action = Kit.word("CL_RESUME")
		act = func() -> void: app.install(version)
		under = Kit.word("CL_PAUSED_HINT")
	else:
		action = Kit.word("CL_INSTALL")
		act = func() -> void: app.install(version)
		var size_bytes := int(entry.sizes.get(ClientConfig.platform, 0))
		if str(entry.manifest) != "" and size_bytes > 0:
			under = Kit.word("CL_SIZE_PARTS" if not app.records.is_empty() else "CL_SIZE") % Kit.bytes(size_bytes)

	if under != "":
		_cluster.add_child(Kit.strip(under, 16, UiStyle.blood.lightened(0.25) if bad else Color(UiStyle.bone, 0.9), STRIP_MOST))
	if _bar:
		_cluster.add_child(_progress_strip)
		_cluster.add_child(_bar)

	_cluster.add_child(Kit.gap(6))
	var buttons := Kit.row(14)
	_play = Kit.primary(action, act, 60)
	_play.custom_minimum_size = Vector2(340, 92)
	_play.disabled = running
	buttons.add_child(key(_play, "play"))
	var change := Kit.button(Kit.word("CL_CHANGE"), shell.open.bind("versions"), 22)
	change.size_flags_vertical = Control.SIZE_SHRINK_END
	buttons.add_child(key(change, "change"))
	_cluster.add_child(buttons)


func _fill_nothing() -> void:
	if not ClientConfig.has_repo():
		_cluster.add_child(Kit.caption(Kit.word("CL_NO_ADDRESS_HEAD"), 40))
		_cluster.add_child(Kit.strip(Kit.word("CL_NO_ADDRESS"), 17, UiStyle.gold, 560.0))
		return
	var head := Kit.caption(Kit.word("CL_CHECKING" if app.refreshing else "CL_NO_VERSIONS"), 40)
	_cluster.add_child(head)
	if app.index.error != "":
		_cluster.add_child(Kit.strip(Kit.error_text(app.index.error), 17, UiStyle.gold, 560.0))
	elif not app.refreshing:
		_cluster.add_child(Kit.strip(Kit.word("CL_NO_VERSIONS_HINT"), 17, Color(UiStyle.bone, 0.9), STRIP_MOST))
	_cluster.add_child(Kit.gap(6))
	_play = Kit.primary(Kit.word("CL_RETRY"), app.refresh, 44)
	_play.custom_minimum_size = Vector2(320, 80)
	_play.disabled = app.refreshing
	_play.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_cluster.add_child(key(_play, "play"))


func _start(version: String) -> void:
	if app.play(version).begins_with("ERR_BROKEN"):
		Dialog.ask(shell, Kit.word("CL_REPAIR"), Kit.word("CL_REPAIR_ASK"), Kit.word("CL_REPAIR"),
			func() -> void: app.install(version, true))


func _mod_warning() -> void:
	var problems := app.mod_problems()
	if problems.is_empty():
		return
	var link := Kit.quiet(Kit.word("CL_MODS_WONT_RUN") % problems.size(), shell.open.bind("mods"), 20)
	for state in ["font_color", "font_focus_color"]:
		link.add_theme_color_override(state, UiStyle.gold)
	link.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_cluster.add_child(key(link, "mods_warning"))


func _fill_news() -> void:
	var version := app.selected()
	var entry := app.entry_of(version) if version != "" else {}
	# The newer one, if there is one: that is the news.
	var newer := app.update_available()
	if newer != "":
		entry = app.entry_of(newer)
	_news_slab.visible = not entry.is_empty()
	var mark := "%s %s %s" % [entry.get("version", ""), str(entry.get("notes", "")).hash(),
		TranslationServer.get_locale()]
	if mark == _news_of or entry.is_empty():
		return
	_news_of = mark
	Kit.clear(_news)
	var head := Kit.text("%s  ·  %s" % [entry.version, Kit.date(entry.date)] if entry.date != "" else
		str(entry.version), 15, UiStyle.spirit)
	_news.add_child(head)
	if str(entry.title) != "":
		_news.add_child(Kit.wrapped(str(entry.title), 20))
	var notes := Kit.notes(str(entry.notes), str(entry.title))
	_news.add_child(Kit.rich(notes, 16) if notes != "" else Kit.wrapped(Kit.word("CL_NO_NOTES"), 16, UiStyle.text_dim))
	_scroll.scroll_vertical = 0
