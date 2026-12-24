class_name ModsPage
extends Page
## The mods: the catalogue of GitHub and those installed. Both are judged against the chosen version of the game.

## The narrowest a card of the catalogue gets; they share the width of the list.
const CARD_WIDTH := 196.0

## The frames of the game already cut into covers, by name.
var _covers: Dictionary = {}
var _card_size := Vector2(CARD_WIDTH, CARD_WIDTH)
var _grid_width := 0.0

var _head: HBoxContainer
var _filters: HFlowContainer
var _search: LineEdit
var _status: InkPanel
var _fitting: HBoxContainer
var _grid: Container
var _grid_scroll: ScrollContainer
var _detail: VBoxContainer
var _detail_scroll: ScrollContainer
var _side: Control
var _repo: LineEdit
var _tab := "catalogue"
var _tag := ""
var _only_fitting := false
var _shown := ""
var _rows: Dictionary = {}


func build() -> void:
	var column := Kit.column(10)
	add_child(column)
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_head = Kit.row(10)
	column.add_child(_head)

	var tools := Kit.row(10)
	column.add_child(tools)
	_search = LineEdit.new()
	_search.custom_minimum_size = Vector2(230, 0)
	_search.placeholder_text = Kit.word("CL_SEARCH")
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_t: String) -> void: _fill_list())
	tools.add_child(_search)
	_filters = HFlowContainer.new()
	_filters.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_filters.add_theme_constant_override("h_separation", 8)
	_filters.add_theme_constant_override("v_separation", 6)
	tools.add_child(_filters)

	var line := Kit.row(14)
	column.add_child(line)
	_fitting = Kit.row(0)
	line.add_child(_fitting)
	_status = Kit.strip("", 15, Color(UiStyle.bone, 0.9), 700.0)
	_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(_status)

	var body := Kit.row(18)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(body)
	_grid = VBoxContainer.new()
	_grid_scroll = Kit.scroll(_grid)
	_grid_scroll.size_flags_stretch_ratio = 0.56
	_grid_scroll.resized.connect(_resized)
	body.add_child(_grid_scroll)

	_detail = Kit.column(10)
	_detail_scroll = Kit.scroll(_detail)
	_side = Kit.slab(_detail_scroll, Vector4(22, 18, 10, 16), 0.93, 6)
	_side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_side.size_flags_stretch_ratio = 0.44
	body.add_child(_side)

	if app.catalogue.mods.is_empty() and Mods.discovered.size() > 1:
		_tab = "installed"
	app.refresh_mods()


func _resized() -> void:
	if _tab == "catalogue" and absf(_grid_scroll.size.x - _grid_width) > 2.0:
		_fill_list.call_deferred()


func refresh() -> void:
	refill(_head, _fill_head)
	refill(_filters, _fill_filters)
	refill(_fitting, _fill_fitting)
	_fill_status()
	_fill_list()


func first_focus() -> Control:
	if _rows.has(_shown) and is_instance_valid(_rows[_shown]):
		return _rows[_shown]
	return _head.get_child(2) as Control if _head.get_child_count() > 2 else null


func stick_scroll() -> ScrollContainer:
	return _detail_scroll if _detail_scroll.is_ancestor_of(get_viewport().gui_get_focus_owner()) else _grid_scroll


func back() -> bool:
	if _search.has_focus() or (_repo and is_instance_valid(_repo) and _repo.has_focus()):
		var first := first_focus()
		if first:
			first.grab_focus()
		return true
	return false


func _fill_head() -> void:
	_head.add_child(Kit.caption(Kit.word("CL_NAV_MODS"), 46))
	_head.add_child(Kit.spacer())
	var count := Mods.discovered.size() - (1 if Mods.find(Mods.CORE_ID) else 0)
	for id: String in ["catalogue", "installed"]:
		var words := Kit.word("CL_TAB_" + id.to_upper())
		if id == "installed" and count > 0:
			words += "  %d" % count
		var chip := Kit.chip(words, id == _tab, func() -> void:
			_tab = id
			_shown = ""
			refresh()
			_grid_scroll.scroll_vertical = 0, 22)
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_head.add_child(key(chip, "tab_" + id))
	var reload := Kit.button(Kit.word("CL_CHECK"), app.refresh_mods, 20)
	reload.disabled = app.fetching_mods or not ClientConfig.has_repo()
	reload.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_head.add_child(key(reload, "reload"))


func _fill_filters() -> void:
	if _tab != "catalogue":
		return
	var tags: Array = []
	for entry: Dictionary in app.catalogue.mods:
		for tag: Variant in entry.tags:
			if str(tag) not in tags:
				tags.append(str(tag))
	tags.sort()
	if _tag != "" and _tag not in tags:
		_tag = ""
	for tag: String in [""] + tags:
		var chip := Kit.chip(Kit.word("CL_ALL") if tag == "" else tag_name(tag), tag == _tag, func() -> void:
			_tag = tag
			refresh(), 17)
		_filters.add_child(key(chip, "tag_" + tag))


## Beside the words on compatibility: whether only what fits the chosen version is shown.
func _fill_fitting() -> void:
	if _tab != "catalogue" or app.selected() == "":
		return
	var fitting := Kit.chip(Kit.word("CL_FITTING") % app.selected(), _only_fitting, func() -> void:
		_only_fitting = not _only_fitting
		refresh(), 16)
	_fitting.add_child(key(fitting, "fitting"))


static func tag_name(tag: String) -> String:
	var name := "CL_TAG_" + tag.to_upper()
	var words := Kit.word(name)
	return tag if words == name else words


func _fill_status() -> void:
	var parts := PackedStringArray()
	if app.selected() != "":
		parts.append(Kit.word("CL_JUDGED") % app.selected())
	if not ClientConfig.has_repo():
		parts.append(Kit.word("CL_NO_ADDRESS"))
	elif app.fetching_mods:
		parts.append(Kit.word("CL_CHECKING"))
	elif app.catalogue.error != "":
		parts.append(Kit.error_text(app.catalogue.error))
	var held := ModStore.waiting()
	if not held.is_empty():
		parts.append(Kit.word("CL_WAITING") % ", ".join(held.map(func(id: String) -> String:
			return str(ModStore.find(app.catalogue.mods, id).get("name", id)))))
	var warn: bool = not ClientConfig.has_repo() or (app.catalogue.error != "" and not app.fetching_mods)
	Kit.restrip(_status, "  ·  ".join(parts), UiStyle.gold if warn else Color(UiStyle.bone, 0.9))


func _fill_list() -> void:
	if _tab == "catalogue":
		var found := _found()
		if found.filter(func(e: Dictionary) -> bool: return e.id == _shown).is_empty():
			_shown = "" if found.is_empty() else str(found[0].id)
		refill(_grid, _fill_grid.bind(found))
	else:
		var mine := _mine()
		if mine.filter(func(m: ModInfo) -> bool: return m.id == _shown).is_empty():
			_shown = "" if mine.is_empty() else mine[0].id
		refill(_grid, _fill_installed.bind(mine))
	_fill_detail()


func _language() -> String:
	return TranslationServer.get_locale().get_slice("_", 0)


func _found() -> Array:
	var words := _search.text.strip_edges().to_lower()
	return app.catalogue.mods.filter(func(e: Dictionary) -> bool:
		if _tag != "" and _tag not in e.tags:
			return false
		if _only_fitting and ModStore.best(e).is_empty():
			return false
		return words == "" or words in ("%s %s %s %s %s" % [e.name, e.id, e.author,
			ModStore.describe(e, _language()), " ".join(e.tags)]).to_lower())


func _mine() -> Array:
	var words := _search.text.strip_edges().to_lower()
	return Mods.discovered.filter(func(m: ModInfo) -> bool:
		return m.id != Mods.CORE_ID and (words == "" or words in ("%s %s %s %s" % [m.name, m.id, m.author,
			ModLibrary.description(m)]).to_lower()))


# --- The catalogue ----------------------------------------------------------------

func _fill_grid(found: Array) -> void:
	_rows = {}
	if found.is_empty():
		var words := "CL_NOTHING_FOUND" if not app.catalogue.mods.is_empty() else \
			"CL_CHECKING" if app.fetching_mods else "CL_NO_CATALOGUE"
		_grid.add_child(Kit.strip(Kit.word(words), 18, Color(UiStyle.bone, 0.9), 420.0))
		return
	_grid_width = _grid_scroll.size.x
	# What the list has for itself: less the margin and the bar of its scroll.
	var bar := _grid_scroll.get_v_scroll_bar().get_combined_minimum_size().x
	var width := maxf(_grid_width - 16.0 - bar, CARD_WIDTH * 2.0 + 12.0)
	var columns := maxi(int((width + 12.0) / (CARD_WIDTH + 12.0)), 2)
	var wide := floorf((width - (columns - 1) * 12.0) / columns)
	_card_size = Vector2(wide, (wide - 16.0) * 9.0 / 16.0 + TextScale.px(20) * 1.4 + TextScale.px(14) * 1.5
		+ TextScale.px(15) * 1.4 + 22.0)
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 12)
	flow.add_theme_constant_override("v_separation", 12)
	_grid.add_child(flow)
	for entry: Dictionary in found:
		var card := _card(entry)
		_rows[entry.id] = card
		flow.add_child(key(card, "m_" + str(entry.id)))


func _card(entry: Dictionary) -> Button:
	var card := Button.new()
	Kit.card(card)
	card.custom_minimum_size = _card_size
	card.clip_contents = true
	card.pressed.connect(_show.bind(entry.id))
	card.focus_entered.connect(_show.bind(entry.id))
	var column := Kit.column(2)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(column)
	column.position = Vector2(8, 8)
	column.size = _card_size - Vector2(16, 14)
	var picture := _picture(entry, str(entry.name))
	picture.custom_minimum_size = Vector2(_card_size.x - 16, (_card_size.x - 16) * 9.0 / 16.0)
	column.add_child(picture)
	var name := Kit.caption(str(entry.name), 20)
	name.clip_text = true
	name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	column.add_child(name)
	var author := Kit.text(str(entry.author), 14, UiStyle.text_dim)
	author.clip_text = true
	column.add_child(author)
	var mark := _state_tag(entry)
	if mark:
		column.add_child(mark)
	var edge := InkPanel.make()
	edge.color = UiStyle.spirit
	edge.rough = 1.2
	edge.visible = entry.id == _shown
	card.add_child(edge)
	edge.position = Vector2(6, _card_size.y - 9)
	edge.size = Vector2(_card_size.x - 12, 5)
	card.set_meta("edge", edge)
	return card


func _state_tag(entry: Dictionary) -> Control:
	if app.mod_busy == entry.id:
		return Kit.tag(Kit.word("CL_PHASE_DOWNLOADING"), UiStyle.spirit, UiStyle.ink)
	match ModStore.state(entry):
		"waiting": return Kit.tag(Kit.word("CL_WAITS_SHORT"), UiStyle.spirit, UiStyle.ink)
		"installed": return Kit.tag(Kit.word("CL_INSTALLED"), Color(UiStyle.bone, 0.85), UiStyle.ink)
		"update": return Kit.tag(Kit.word("CL_HAS_UPDATE"), UiStyle.gold, UiStyle.ink)
		"incompatible": return Kit.tag(Kit.word("CL_INCOMPATIBLE"), Color(UiStyle.blood, 0.9))
	return null


## The picture of a mod of the catalogue, fetched once; its first letters until it is there, or if it has none.
func _picture(entry: Dictionary, name: String) -> Control:
	var url := str(entry.get("picture", ""))
	var frame := TextureRect.new()
	frame.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	frame.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.clip_contents = true
	frame.draw.connect(_draw_blank.bind(frame, name))
	if url == "":
		return frame
	if shell.pictures.has(url):
		frame.texture = shell.pictures[url]
	else:
		shell.pictures[url] = null
		_fetch_picture(entry, url)
	return frame


## A mod without a picture gets a cover of its own: a piece of a frame of the game, always the same for its name,
## sunk into ink, with its first letters.
func _draw_blank(frame: TextureRect, name: String) -> void:
	if frame.texture:
		return
	# Which frame, how close and where: bytes of the name's sum, so that names alike do not get covers alike.
	var sum := name.md5_buffer()
	var which: String = LiveBackground.FRAMES[sum[0] % LiveBackground.FRAMES.size()]
	# Held on to: what is drawn does not keep its texture alive.
	if not _covers.has(which):
		_covers[which] = load("res://art/%s.jpg" % which)
	var art: Texture2D = _covers[which]
	var whole := art.get_size()
	var width_part := whole.x * (0.45 + 0.3 * sum[1] / 255.0)
	var part := Vector2(width_part, width_part * frame.size.y / maxf(frame.size.x, 1.0))
	# Towards the middle and low: the top of most frames is bare sky.
	var at := (whole - part) * Vector2(0.15 + 0.7 * sum[2] / 255.0, 0.55 + 0.4 * sum[3] / 255.0)
	frame.draw_texture_rect_region(art, Rect2(Vector2.ZERO, frame.size), Rect2(at, part), Color(0.5, 0.62, 0.74))
	var letters := HudStyle.monogram(name)
	var font := HudStyle.display()
	var height := int(frame.size.y * 0.46)
	var baseline := Vector2(frame.size.x * 0.06, frame.size.y * 0.86)
	var width := font.get_string_size(letters, HORIZONTAL_ALIGNMENT_LEFT, -1, height).x
	Ink.paint_slab(frame.get_canvas_item(), Rect2(Vector2(baseline.x, baseline.y + 4), Vector2(width, 4)),
		Color(UiStyle.spirit, 0.9), Vector2(3, 1), 1.0, sum[4] % 64)
	frame.draw_string_outline(font, baseline, letters, HORIZONTAL_ALIGNMENT_LEFT, -1, height, 10, Color(UiStyle.ink, 0.8))
	frame.draw_string(font, baseline, letters, HORIZONTAL_ALIGNMENT_LEFT, -1, height, UiStyle.bone)


func _fetch_picture(entry: Dictionary, url: String) -> void:
	var owner_shell := shell
	var image: Image = await Worker.run(get_tree(), ModStore.picture.bind(entry))
	if image == null or not is_instance_valid(owner_shell):
		return
	owner_shell.pictures[url] = ImageTexture.create_from_image(image)
	if owner_shell.page is ModsPage:
		owner_shell.page.refresh()


func _show(id: String) -> void:
	if id == _shown:
		return
	_shown = id
	for other: String in _rows:
		(_rows[other].get_meta("edge") as Control).visible = other == id
	_fill_detail()
	_detail_scroll.scroll_vertical = 0


# --- The installed ----------------------------------------------------------------

func _fill_installed(mine: Array) -> void:
	_rows = {}
	if mine.is_empty():
		_grid.add_child(Kit.wrapped(Kit.word("CL_NO_MODS" if Mods.discovered.size() <= 1 else "CL_NOTHING_FOUND"),
			18, UiStyle.text_dim))
		return
	var problems := app.mod_problems()
	for info: ModInfo in mine:
		var row := Kit.row(8)
		var on := CheckButton.new()
		on.button_pressed = info.enabled
		on.toggled.connect(func(value: bool) -> void: app.set_mod_enabled(info.id, value))
		row.add_child(key(on, "on_" + info.id))
		var card := Button.new()
		Kit.card(card)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.custom_minimum_size = Vector2(0, TextScale.px(54))
		card.clip_contents = true
		card.pressed.connect(_show.bind(info.id))
		card.focus_entered.connect(_show.bind(info.id))
		var words := Kit.column(0)
		words.mouse_filter = Control.MOUSE_FILTER_IGNORE
		words.alignment = BoxContainer.ALIGNMENT_CENTER
		card.add_child(words)
		words.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		words.offset_left = 18
		words.offset_right = -10
		var head := Kit.caption("%s  %s" % [info.name, info.version], 22,
			UiStyle.bone if info.enabled else UiStyle.text_dim)
		head.clip_text = true
		words.add_child(head)
		var trouble: Array = problems.get(info.id, [])
		var under := Kit.text(_trouble(trouble) if not trouble.is_empty()
			else info.author, 14, UiStyle.blood.lightened(0.3) if not trouble.is_empty() else UiStyle.text_dim)
		under.clip_text = true
		under.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		words.add_child(under)
		var edge := InkPanel.make()
		edge.color = UiStyle.spirit
		edge.rough = 1.2
		edge.visible = info.id == _shown
		card.add_child(edge)
		edge.position = Vector2(4, 8)
		edge.size = Vector2(5, TextScale.px(54) - 16)
		card.set_meta("edge", edge)
		_rows[info.id] = card
		row.add_child(key(card, "i_" + info.id))
		for step: int in [-1, 1]:
			var arrow := _arrow(step)
			arrow.disabled = not _can_move(info.id, step)
			arrow.pressed.connect(app.move_mod.bind(info.id, step))
			row.add_child(key(arrow, "move%d_%s" % [step, info.id]))
		_grid.add_child(row)


## Why a mod would not run, with the names of the mods it speaks of.
func _trouble(reason: Array) -> String:
	var args: Array = reason.slice(1).map(func(value: Variant) -> Variant:
		var found := Mods.find(str(value))
		return found.name if found else str(ModStore.find(app.catalogue.mods, str(value)).get("name", value)))
	return Kit.message(str(reason[0]), args)


func _can_move(id: String, step: int) -> bool:
	var at := Mods.discovered.find(Mods.find(id))
	return at + step >= 1 and at + step < Mods.discovered.size() and _search.text == ""


func _arrow(step: int) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(36, 36)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.tooltip_text = Kit.word("CL_EARLIER" if step < 0 else "CL_LATER")
	var pad := Vector2(4, 4)
	b.add_theme_stylebox_override("normal", InkBox.make(UiStyle.raised, pad, Vector2.ZERO, 5))
	b.add_theme_stylebox_override("disabled", InkBox.make(Color(UiStyle.raised, 0.4), pad, Vector2.ZERO, 5))
	b.add_theme_stylebox_override("hover", InkBox.make(Color(UiStyle.bone, 0.35), pad, Vector2.ZERO, 5))
	b.draw.connect(func() -> void:
		var mid := b.size * 0.5
		var up := float(step)
		b.draw_colored_polygon(PackedVector2Array([mid + Vector2(-8, -5 * up), mid + Vector2(8, -5 * up),
			mid + Vector2(0, 6 * up)]), Color(UiStyle.bone, 0.25 if b.disabled else 0.9)))
	return b


# --- The one shown -----------------------------------------------------------------

func _fill_detail() -> void:
	_repo = null
	refill(_detail, _fill_catalogue_detail if _tab == "catalogue" else _fill_installed_detail)


func _fill_catalogue_detail() -> void:
	var entry := ModStore.find(app.catalogue.mods, _shown)
	_side.visible = not entry.is_empty()
	if entry.is_empty():
		return
	var picture := _picture(entry, str(entry.name))
	picture.custom_minimum_size = Vector2(0, clampf(size.x * 0.18, 150.0, 240.0))
	_detail.add_child(picture)
	_detail.add_child(Kit.wrapped(str(entry.name), 26))
	var installed := Mods.find(entry.id)
	var newest := ModStore.best(entry)
	var shown_version: Dictionary = newest if not newest.is_empty() else entry.versions[0]
	var facts := PackedStringArray()
	if entry.author != "":
		facts.append(str(entry.author))
	facts.append(Kit.word("CL_VERSION_SHORT") % str(shown_version.version))
	if int(shown_version.get("size", 0)) > 0:
		facts.append(Kit.bytes(int(shown_version.size)))
	if str(shown_version.get("date", "")) != "":
		facts.append(Kit.date(str(shown_version.date)))
	_detail.add_child(Kit.wrapped("  ·  ".join(facts), 15, UiStyle.text_dim))

	var buttons := HFlowContainer.new()
	buttons.add_theme_constant_override("h_separation", 10)
	buttons.add_theme_constant_override("v_separation", 8)
	_detail.add_child(buttons)
	var state := ModStore.state(entry)
	if state == "available" or state == "update":
		var words := "CL_PHASE_DOWNLOADING" if app.mod_busy == entry.id else \
			"CL_UPDATE" if state == "update" else "CL_INSTALL"
		var install := Kit.primary(Kit.word(words), func() -> void: app.install_mod(entry.id), 28)
		install.disabled = app.mod_busy != ""
		buttons.add_child(key(install, "main"))
	if installed:
		buttons.add_child(key(Kit.button(Kit.word("CL_DELETE"), _ask_remove.bind(entry.id), 22), "remove"))

	if state == "waiting":
		_detail.add_child(Kit.wrapped(Kit.word("CL_WAITS"), 16, UiStyle.spirit))
	elif state == "incompatible" or (installed and newest.is_empty()):
		var reason := ModRequirements.api_problem(ModStore.info_of(entry, entry.versions[0]))
		_detail.add_child(Kit.wrapped(_trouble(reason) if not reason.is_empty()
			else Kit.word("CL_INCOMPATIBLE"), 16, UiStyle.blood.lightened(0.3)))
	elif installed:
		_detail.add_child(Kit.wrapped(Kit.word("CL_INSTALLED_VERSION") % installed.version, 15, UiStyle.spirit))

	_detail.add_child(UiTheme.rule())
	_detail.add_child(Kit.wrapped(ModStore.describe(entry, _language()), 16, Color(UiStyle.bone, 0.88)))
	_needs(shown_version)
	if not entry.tags.is_empty():
		_detail.add_child(Kit.wrapped(", ".join(entry.tags.map(func(t: Variant) -> String:
			return tag_name(str(t)))), 14, UiStyle.text_dim))
	if entry.versions.size() > 1:
		var others: Array = entry.versions.map(func(v: Dictionary) -> String: return str(v.version))
		_detail.add_child(Kit.wrapped(Kit.word("CL_ALL_VERSIONS") % ", ".join(others), 14, UiStyle.text_dim))


## What a version of the catalogue needs and cannot run beside, each with how it stands here.
func _needs(version: Dictionary) -> void:
	for group: Array in [["CL_NEEDS", version.get("requires", {})], ["CL_CONFLICTS", version.get("conflicts", {})]]:
		if not group[1] is Dictionary or group[1].is_empty():
			continue
		_detail.add_child(Kit.caption(Kit.word(group[0]), 18))
		for id: String in group[1]:
			var other := ModStore.find(app.catalogue.mods, id)
			var found := Mods.find(id)
			var name := str(other.get("name", found.name if found else id))
			var wanted := str(group[1][id])
			var words := name + (" " + wanted if wanted != "" else "")
			var color := UiStyle.bone
			if group[0] == "CL_NEEDS":
				var here := found != null and ModRequirements.satisfies(found.version, wanted)
				words += "  —  " + Kit.word("CL_IS_HERE" if here else "CL_WILL_INSTALL")
				color = UiStyle.spirit if here else UiStyle.text_dim
			elif found and found.enabled and ModRequirements.satisfies(found.version, wanted):
				words += "  —  " + Kit.word("CL_IS_ON")
				color = UiStyle.blood.lightened(0.3)
			_detail.add_child(Kit.wrapped(words, 15, color))


func _ask_remove(id: String) -> void:
	var info := Mods.find(id)
	if info == null:
		return
	var body := Kit.word("CL_REMOVE_MOD_ASK") % info.name
	var needed := ModStore.needed_by(id)
	if not needed.is_empty():
		body += "\n\n" + Kit.word("CL_NEEDED_BY") % ", ".join(needed)
	Dialog.ask(shell, Kit.word("CL_DELETE"), body, Kit.word("CL_DELETE"), func() -> void: app.remove_mod(id))


func _fill_installed_detail() -> void:
	_side.visible = true
	var info := Mods.find(_shown) if _shown != "" else null
	if info and info.id != Mods.CORE_ID:
		_detail.add_child(Kit.wrapped(info.name, 24))
		var source := ModLibrary.source_of(info)
		var facts := PackedStringArray([Kit.word("CL_VERSION_SHORT") % info.version])
		if info.author != "":
			facts.append(info.author)
		if source != "":
			facts.append(source)
		_detail.add_child(Kit.wrapped("  ·  ".join(facts), 15, UiStyle.text_dim))
		var buttons := HFlowContainer.new()
		buttons.add_theme_constant_override("h_separation", 10)
		var entry := ModStore.find(app.catalogue.mods, info.id)
		if not entry.is_empty() and ModStore.state(entry) == "update":
			var update := Kit.primary(Kit.word("CL_UPDATE"), func() -> void: app.install_mod(info.id), 24)
			update.disabled = app.mod_busy != ""
			buttons.add_child(key(update, "main"))
		buttons.add_child(key(Kit.button(Kit.word("CL_DELETE"), _ask_remove.bind(info.id), 20), "remove"))
		_detail.add_child(buttons)
		if info.id in ModStore.waiting():
			_detail.add_child(Kit.wrapped(Kit.word("CL_WAITS"), 16, UiStyle.spirit))
		var text := ModLibrary.description(info)
		if text != "":
			_detail.add_child(Kit.wrapped(text, 15, Color(UiStyle.bone, 0.85)))
		_detail.add_child(UiTheme.rule())
	_fill_profiles()
	_fill_from_repo()


func _fill_profiles() -> void:
	_detail.add_child(Kit.caption(Kit.word("CL_PROFILES"), 24))
	_detail.add_child(Kit.wrapped(Kit.word("CL_PROFILES_HINT"), 14, UiStyle.text_dim))
	var profiles := ModLibrary.profiles()
	for name: String in profiles:
		var row := Kit.row(8)
		var apply := Kit.button(name, _apply_profile.bind(name), 20)
		apply.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		apply.alignment = HORIZONTAL_ALIGNMENT_LEFT
		apply.clip_text = true
		row.add_child(key(apply, "apply_" + name))
		row.add_child(key(Kit.quiet(Kit.word("CL_COPY"), func() -> void:
			DisplayServer.clipboard_set(ModLibrary.export_profile(name))
			shell.toasts.say(Kit.word("CL_COPIED"), "info"), 16), "copy_" + name))
		row.add_child(key(Kit.quiet("✕", func() -> void:
			Dialog.ask(shell, Kit.word("CL_DELETE"), Kit.word("CL_DELETE_PROFILE") % name, Kit.word("CL_DELETE"),
				func() -> void:
					ModLibrary.delete_profile(name)
					_fill_detail()), 18), "del_" + name))
		_detail.add_child(row)
	var save := Kit.row(8)
	var named := LineEdit.new()
	named.placeholder_text = Kit.word("CL_PROFILE_NAME")
	named.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	named.max_length = 40
	var keep := func() -> void:
		if ModLibrary.clean_name(named.text) != "":
			ModLibrary.save_profile(named.text)
			_fill_detail()
	named.text_submitted.connect(func(_t: String) -> void: keep.call())
	save.add_child(key(named, "profile_name"))
	save.add_child(key(Kit.button(Kit.word("CL_SAVE"), keep, 20), "profile_save"))
	_detail.add_child(save)
	_detail.add_child(key(Kit.quiet(Kit.word("CL_PASTE_PROFILE"), _import_profile, 18), "profile_paste"))


func _apply_profile(name: String) -> void:
	var missing := ModLibrary.apply_profile(name)
	if not missing.is_empty():
		shell.toasts.say(Kit.word("CL_PROFILE_MISSING") % ", ".join(missing), "bad")
	else:
		shell.toasts.say(Kit.word("CL_PROFILE_APPLIED") % name, "good")
	refresh()


func _import_profile() -> void:
	var found := ModLibrary.import_profile(DisplayServer.clipboard_get())
	if found.is_empty():
		shell.toasts.say(Kit.word("CL_NOT_A_PROFILE"), "bad")
		return
	_fill_detail()
	if not found.missing.is_empty():
		shell.toasts.say(Kit.word("CL_PROFILE_MISSING") % ", ".join(found.missing.map(
			func(m: Array) -> String: return str(m[0]))), "info")


func _fill_from_repo() -> void:
	_detail.add_child(UiTheme.rule())
	_detail.add_child(Kit.caption(Kit.word("CL_FROM_REPO"), 24))
	_detail.add_child(Kit.wrapped(Kit.word("CL_FROM_REPO_HINT"), 14, UiStyle.text_dim))
	var row := Kit.row(8)
	var field := LineEdit.new()
	field.placeholder_text = "owner/repo"
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_repo = field
	var take := func() -> void:
		if field.text.strip_edges() != "":
			app.install_repo(field.text)
	field.text_submitted.connect(func(_t: String) -> void: take.call())
	row.add_child(key(field, "repo"))
	var button := Kit.button(Kit.word("CL_INSTALL"), take, 20)
	button.disabled = app.mod_busy != ""
	row.add_child(key(button, "repo_install"))
	_detail.add_child(row)
	_detail.add_child(key(Kit.quiet(Kit.word("CL_MODS_FOLDER"), func() -> void:
		DirAccess.make_dir_recursive_absolute(ClientConfig.mods_dir())
		OS.shell_show_in_file_manager(ClientConfig.mods_dir()), 18), "mods_folder"))
