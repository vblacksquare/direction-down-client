class_name ModsPage
extends Page
## The mods: the catalogue of GitHub and those installed. Both are judged against the chosen version of the game.
## The catalogue is searched on this machine (ModSearch): by words, by tags of three groups and in a chosen order.
## The page opens with a loader in the place of the list; the mods are put there after it, a few in each frame.

## The narrowest a card of the catalogue gets; they share the width of the list.
const CARD_WIDTH := 196.0
## Cards made at once: the rest wait for "show more", so that a long list stays quick.
const PAGE_SIZE := 48
## Typing is followed after a pause this long.
const TYPING_PAUSE := 0.12
## The first mods come when the page has slid in, seconds; making them takes at most so much of a frame, microseconds.
const LEAD := 0.3
const FRAME_SHARE := 4000
## A picture that comes sooner, from the cache, shows no loader.
## The frames of the game (art/) that covers of mods without a picture are cut from.
const COVERS := ["towers", "warden", "lineup", "ring", "climb", "face", "swarm"]
const PICTURE_PATIENCE := 0.15
## The kinds of things a mod may add, in the order they are told.
const ADDS := ["character", "item", "ability", "enemy", "boss", "map", "planet", "mode", "interface", "look", "sound"]

var _card_size := Vector2(CARD_WIDTH, CARD_WIDTH)
var _grid_width := 0.0
var _refit_due := false
## Whether the list was ever filled, whether it waits for LEAD, and how long the page has been seen.
var _loaded := false
var _waiting := false
var _age := 0.0
## What is still to be put into the list, one mod in each, while it is filled in steps.
var _steps: Array[Callable] = []
var _loader: Control
var _strokes: InkLoader

var _head: HBoxContainer
var _groups: HFlowContainer
var _panel: InkPanel
var _choices: HFlowContainer
var _search: LineEdit
var _typing: Timer
var _status: InkPanel
var _chosen: HFlowContainer
var _grid: Container
var _grid_scroll: ScrollContainer
var _detail: VBoxContainer
var _detail_scroll: ScrollContainer
var _side: Control
var _repo: LineEdit
var _tab := "catalogue"
## The tags a mod has to have, the order, and the group whose choices are open ("kind", ..., "order" or "").
var _tags: Array = []
var _order := "relevance"
var _open := ""
var _only_fitting := false
var _limit := PAGE_SIZE
var _result := {"found": [], "counts": {}}
## Ids of the mods the chosen version can run, for the list and the version they were told for.
var _fits: Dictionary = {}
var _fits_for: Array = []
var _shown := ""
var _rows: Dictionary = {}
## Address -> the frames that wait for that picture.
var _frames: Dictionary = {}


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
	_search.max_length = 80
	_search.text_changed.connect(func(_t: String) -> void: _typing.start())
	_search.text_submitted.connect(func(_t: String) -> void:
		_typed()
		if _rows.has(_shown):
			(_rows[_shown] as Control).grab_focus())
	tools.add_child(_search)
	_typing = Timer.new()
	_typing.one_shot = true
	_typing.wait_time = TYPING_PAUSE
	_typing.timeout.connect(_typed)
	add_child(_typing)
	_groups = _flow()
	_groups.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tools.add_child(_groups)

	_choices = _flow()
	_panel = Kit.slab(_choices, Vector4(14, 8, 14, 8), 0.93, 7)
	column.add_child(_panel)

	var line := Kit.row(14)
	column.add_child(line)
	_chosen = _flow()
	line.add_child(_chosen)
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


func opened() -> void:
	_resized()
	app.refresh_mods()


static func _flow() -> HFlowContainer:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 8)
	flow.add_theme_constant_override("v_separation", 6)
	flow.mouse_filter = Control.MOUSE_FILTER_PASS
	return flow


## The cards share the width of the list. It changes several times while the page is laid out: they are made once.
func _resized() -> void:
	if _refit_due or not visible or _tab != "catalogue" or absf(_grid_scroll.size.x - _grid_width) <= 2.0:
		return
	_refit_due = true
	_refit.call_deferred()


func _refit() -> void:
	_refit_due = false
	if not _waiting:
		_fill_list(not _steps.is_empty())


func refresh() -> void:
	refill(_head, _fill_head)
	_fill_status()
	if not _loaded:
		_load()
	else:
		_fill_list(not _steps.is_empty())


## The page without its mods yet: they follow from tick().
func _load() -> void:
	_waiting = true
	_steps.clear()
	_rows = {}
	refill(_groups, _fill_groups)
	refill(_chosen, _fill_chosen)
	refill(_grid, _add_loader)
	_panel.visible = false
	_side.visible = false


func _add_loader() -> void:
	var column := Kit.column(6)
	column.add_child(Kit.gap(30))
	var was := _strokes.time if is_instance_valid(_strokes) else 0.0
	_strokes = InkLoader.new()
	_strokes.time = was
	_strokes.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(_strokes)
	var words := Kit.strip(Kit.word("CL_LOADING_MODS"), 17, Color(UiStyle.bone, 0.9), 420.0)
	words.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(words)
	column.add_child(Kit.gap(20))
	_grid.add_child(column)
	_loader = column


func tick(delta: float) -> void:
	_age += delta
	if _waiting:
		if _age >= LEAD:
			_fill_list(true)
		return
	var until := Time.get_ticks_usec() + FRAME_SHARE
	while not _steps.is_empty() and Time.get_ticks_usec() < until:
		(_steps.pop_front() as Callable).call()


## Puts what the steps make into the list: now, or a few in each frame with the loader below them.
func _fill_with(steps: Array[Callable], gradually: bool) -> void:
	if not gradually:
		for step in steps:
			step.call()
		return
	_add_loader()
	# The one shown on the right comes right after the first of the list.
	steps.insert(mini(1, steps.size()), func() -> void:
		_fill_detail()
		if _side.visible:
			Kit.appear(_side))
	steps.append(func() -> void:
		_grid.remove_child(_loader)
		_loader.queue_free())
	_steps = steps


## A mod has come into the list by a step.
func _came(id: String, whole: Control, focus: Control) -> void:
	Kit.appear(whole)
	_grid.move_child(_loader, -1)
	# The page was opened with nothing of the list to stand on.
	if id == _shown:
		var held := get_viewport().gui_get_focus_owner()
		if held == null or held == _head.get_child(2):
			focus.grab_focus()


func tell_checking() -> void:
	refill(_head, _fill_head)
	_fill_status()
	# An empty list says itself whether it is being asked for.
	if app.catalogue.mods.is_empty() and not _waiting:
		_fill_list()


func first_focus() -> Control:
	if _rows.has(_shown) and is_instance_valid(_rows[_shown]):
		return _rows[_shown]
	return _head.get_child(2) as Control if _head.get_child_count() > 2 else null


func stick_scroll() -> ScrollContainer:
	var held := get_viewport().gui_get_focus_owner()
	return _detail_scroll if held and _detail_scroll.is_ancestor_of(held) else _grid_scroll


func back() -> bool:
	if _open != "":
		var was := _open
		_open = ""
		_fill_list()
		_focus_key(_groups, "group_" + was)
		return true
	if _search.has_focus() or (_repo and is_instance_valid(_repo) and _repo.has_focus()):
		var first := first_focus()
		if first:
			first.grab_focus()
		return true
	return false


func _focus_key(box: Node, name: String) -> void:
	for c: Control in _controls(box):
		if str(c.get_meta("key", "")) == name:
			c.grab_focus()
			return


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
			_open = ""
			refill(_head, _fill_head)
			_fill_status()
			_fill_list()
			to_top(_grid_scroll), 22)
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_head.add_child(key(chip, "tab_" + id))
	var reload := Kit.button(Kit.word("CL_CHECK"), app.refresh_mods, 20)
	reload.disabled = app.fetching_mods or not ClientConfig.has_repo()
	reload.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_head.add_child(key(reload, "reload"))


## The buttons that open the choices: the three groups of tags and the order.
func _fill_groups() -> void:
	if _tab != "catalogue":
		return
	for group: Dictionary in ModTags.groups():
		var chosen := _tags.filter(func(t: String) -> bool: return ModTags.group_of(t) == group.id).size()
		var words := str(group.name.get(_language(), group.name.en))
		if chosen > 0:
			words += " · %d" % chosen
		_groups.add_child(key(_group_button(words, group.id), "group_" + str(group.id)))
	_groups.add_child(key(_group_button(Kit.word("CL_ORDER") % Kit.word("CL_ORDER_" + _order.to_upper()), "order"),
		"group_order"))


func _group_button(words: String, id: String) -> Button:
	return Kit.chip(words + ("  ▴" if _open == id else "  ▾"), _open == id, func() -> void:
		_open = "" if _open == id else id
		_fill_list(), 17)


## The choices of the open group: its tags with how many of the found mods have each, or the orders.
func _fill_choices() -> void:
	if _open == "order":
		for order: String in ModSearch.ORDERS:
			var chip := Kit.chip(Kit.word("CL_ORDER_" + order.to_upper()), order == _order, func() -> void:
				_order = order
				_open = ""
				_refilter()
				_focus_key(_groups, "group_order"), 16)
			_choices.add_child(key(chip, "order_" + order))
		return
	for group: Dictionary in ModTags.groups():
		if group.id != _open:
			continue
		for tag: Dictionary in group.tags:
			var id := str(tag.id)
			var count := int(_result.counts.get(id, 0))
			if count == 0 and id not in _tags:
				continue
			var chip := Kit.chip("%s  %d" % [tag_name(id), count], id in _tags, _toggle_tag.bind(id), 16)
			_choices.add_child(key(chip, "tag_" + id))
	if _choices.get_child_count() == 0:
		_choices.add_child(Kit.text(Kit.word("CL_NO_TAGS_HERE"), 15, UiStyle.text_dim))


## What narrows the list now, each to be taken off with a press; and whether only what fits the version is shown.
func _fill_chosen() -> void:
	if _tab != "catalogue":
		return
	if app.selected() != "":
		var fitting := Kit.chip(Kit.word("CL_FITTING") % app.selected(), _only_fitting, func() -> void:
			_only_fitting = not _only_fitting
			_refilter(), 16)
		_chosen.add_child(key(fitting, "fitting"))
	for tag: String in _tags:
		var chip := Kit.chip(tag_name(tag) + "  ✕", true, _toggle_tag.bind(tag), 16)
		_chosen.add_child(key(chip, "chosen_" + tag))
	if not _tags.is_empty() or _search.text.strip_edges() != "":
		var count := Kit.text(Kit.word("CL_FOUND") % _result.found.size(), 15, UiStyle.text_dim)
		count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_chosen.add_child(count)
	_chosen.custom_minimum_size.x = _chosen_width()


## The row of chosen filters shares its line with the status, which keeps its own width.
func _chosen_width() -> float:
	var wide := 0.0
	for child: Control in _chosen.get_children():
		wide += child.get_combined_minimum_size().x + 8.0
	return minf(wide, size.x * 0.62)


func _toggle_tag(tag: String) -> void:
	if tag in _tags:
		_tags.erase(tag)
	else:
		_tags.append(tag)
	_refilter()


func _typed() -> void:
	_typing.stop()
	_refilter()


## After a filter or the order changed: the list from its top.
func _refilter() -> void:
	_limit = PAGE_SIZE
	_fill_list()
	to_top(_grid_scroll)


static func tag_name(tag: String) -> String:
	if ModTags.known(tag):
		return ModTags.name_of(tag, TranslationServer.get_locale().get_slice("_", 0))
	# Words the lists before the vocabulary used.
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


## `gradually`: the mods come in steps. What the player asks for on the page is there at once.
func _fill_list(gradually: bool = false) -> void:
	# After _load() the filters are in their places already.
	var filters := not _waiting
	_waiting = false
	_steps.clear()
	_loaded = _tab != "catalogue" or not app.catalogue.mods.is_empty() or not app.fetching_mods
	if _tab == "catalogue":
		_result = _find(_search.text, _tags, _only_fitting)
		var found: Array = _result.found
		var near := found.slice(0, _limit)
		if near.filter(func(e: Dictionary) -> bool: return e.id == _shown).is_empty():
			_shown = "" if near.is_empty() else str(near[0].id)
		if filters:
			refill(_groups, _fill_groups)
			refill(_choices, _fill_choices if _open != "" else func() -> void: pass)
			refill(_chosen, _fill_chosen)
		refill(_grid, _fill_grid.bind(found, gradually))
	else:
		var mine := _mine()
		if mine.filter(func(m: ModInfo) -> bool: return m.id == _shown).is_empty():
			_shown = "" if mine.is_empty() else mine[0].id
		refill(_groups, _fill_groups)
		refill(_choices, func() -> void: pass)
		refill(_chosen, _fill_chosen)
		refill(_grid, _fill_installed.bind(mine, gradually))
	_panel.visible = _tab == "catalogue" and _open != ""
	if _steps.is_empty():
		_fill_detail()


func _find(words: String, tags: Array, only_fitting: bool) -> Dictionary:
	var allowed: Variant = null
	if only_fitting:
		var told := [app.catalogue.mods, ModRequirements.game_api]
		if _fits_for.size() != 2 or not is_same(_fits_for[0], told[0]) or _fits_for[1] != told[1]:
			_fits_for = told
			_fits = {}
			for entry: Dictionary in app.catalogue.mods:
				if not ModStore.best(entry).is_empty():
					_fits[entry.id] = true
		allowed = _fits
	return ModSearch.of(app.catalogue.mods).query(words, tags, _order, allowed)


func _language() -> String:
	return TranslationServer.get_locale().get_slice("_", 0)


## Words of strangers are shown as they are: a name that happens to be a key of a text is not translated.
static func _theirs(label: Label) -> Label:
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	return label


func _mine() -> Array:
	var words := _search.text.strip_edges().to_lower()
	return Mods.discovered.filter(func(m: ModInfo) -> bool:
		return m.id != Mods.CORE_ID and (words == "" or words in ("%s %s %s %s" % [m.name, m.id, m.author,
			ModLibrary.description(m)]).to_lower()))


# --- The catalogue ----------------------------------------------------------------

func _fill_grid(found: Array, gradually: bool = false) -> void:
	_rows = {}
	_frames = {}
	if found.is_empty():
		if app.catalogue.mods.is_empty():
			if app.fetching_mods:
				_add_loader()
			else:
				_grid.add_child(Kit.strip(Kit.word("CL_NO_CATALOGUE"), 18, Color(UiStyle.bone, 0.9), 420.0))
		else:
			_fill_nothing()
		return
	_grid_width = _grid_scroll.size.x
	# What the list has for itself: less the margin and the bar of its scroll.
	var bar := _grid_scroll.get_v_scroll_bar().get_combined_minimum_size().x
	var width := maxf(_grid_width - 16.0 - bar, CARD_WIDTH * 2.0 + 12.0)
	var columns := maxi(int((width + 12.0) / (CARD_WIDTH + 12.0)), 2)
	var wide := floorf((width - (columns - 1) * 12.0) / columns)
	_card_size = Vector2(wide, (wide - 16.0) * 9.0 / 16.0 + TextScale.px(20) * 1.4 + TextScale.px(14) * 1.4 * 3.0
		+ TextScale.px(15) * 1.4 + 18.0)
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 12)
	flow.add_theme_constant_override("v_separation", 12)
	if not gradually:
		# Its height is known before it is laid out, or the list would be short for a moment and flash its top.
		var lines := ceilf(minf(found.size(), _limit) / columns)
		flow.custom_minimum_size.y = lines * _card_size.y + (lines - 1.0) * 12.0
	_grid.add_child(flow)
	var steps: Array[Callable] = []
	for entry: Dictionary in found.slice(0, _limit):
		steps.append(func() -> void:
			var card := _card(entry)
			_rows[entry.id] = card
			flow.add_child(key(card, "m_" + str(entry.id)))
			if gradually:
				_came(entry.id, card, card))
	if found.size() > _limit:
		steps.append(func() -> void:
			var more := Kit.button(Kit.word("CL_MORE") % (found.size() - _limit), _show_more, 20)
			more.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			_grid.add_child(key(more, "more")))
	_fill_with(steps, gradually)


func _show_more() -> void:
	var first := _limit
	_limit += PAGE_SIZE
	_fill_list()
	# On the first of those that came.
	var found: Array = _result.found
	if first < found.size() and _rows.has(found[first].id):
		(_rows[found[first].id] as Control).grab_focus()


## Nothing is found: the offer to take off the filter that hides the most.
func _fill_nothing() -> void:
	_grid.add_child(Kit.strip(Kit.word("CL_NOTHING_FOUND"), 18, Color(UiStyle.bone, 0.9), 420.0))
	var offers: Array = []
	var words := _search.text.strip_edges()
	if words != "":
		offers.append([_find("", _tags, _only_fitting).found.size(), Kit.word("CL_THE_WORDS") % words, func() -> void:
			_search.clear()
			_refilter()])
	for tag: String in _tags:
		offers.append([_find(words, _tags.filter(func(t: String) -> bool: return t != tag), _only_fitting).found.size(),
			tag_name(tag), _toggle_tag.bind(tag)])
	if _only_fitting:
		offers.append([_find(words, _tags, false).found.size(), Kit.word("CL_FITTING") % app.selected(), func() -> void:
			_only_fitting = false
			_refilter()])
	offers.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var best: Array = offers[0] if not offers.is_empty() and offers[0][0] > 0 else []
	var button := Kit.button(Kit.word("CL_DROP") % [best[1], best[0]] if not best.is_empty()
		else Kit.word("CL_DROP_ALL"), func() -> void:
			if best.is_empty():
				_search.clear()
				_tags = []
				_only_fitting = false
				_refilter()
			else:
				(best[2] as Callable).call()
			var first := first_focus()
			if first:
				first.grab_focus(), 18)
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	button.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_grid.add_child(key(button, "drop"))


func _card(entry: Dictionary) -> Button:
	var card := Button.new()
	Kit.card(card)
	card.custom_minimum_size = _card_size
	card.clip_contents = true
	card.pressed.connect(_show.bind(entry.id))
	card.focus_entered.connect(_show.bind(entry.id))
	var column := Kit.column(1)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(column)
	column.position = Vector2(8, 8)
	column.size = _card_size - Vector2(16, 14)
	var picture := _picture(entry, str(entry.name))
	picture.custom_minimum_size = Vector2(_card_size.x - 16, (_card_size.x - 16) * 9.0 / 16.0)
	column.add_child(picture)
	var name := _theirs(Kit.caption(str(entry.name), 20))
	var author := _theirs(Kit.text(str(entry.author), 14, UiStyle.text_dim))
	var kind := Kit.text(Kit.word("CL_OFFICIAL" if entry.official else "CL_COMMUNITY"), 14,
		UiStyle.spirit if entry.official else UiStyle.gold)
	var tags := _theirs(Kit.text(", ".join(entry.tags.slice(0, 4).map(func(t: String) -> String:
		return tag_name(t))), 14, Color(UiStyle.bone, 0.75)))
	var stats := Kit.text(_stats(entry), 14, UiStyle.text_dim)
	var who := Kit.row(8)
	who.mouse_filter = Control.MOUSE_FILTER_IGNORE
	author.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	who.add_child(author)
	who.add_child(kind)
	for line: Control in [name, who, tags, stats]:
		if line is Label:
			(line as Label).clip_text = true
			(line as Label).text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		column.add_child(line)
	author.clip_text = true
	author.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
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


## Stars, downloads and when it was renewed, what of them there is.
func _stats(entry: Dictionary) -> String:
	var parts := PackedStringArray()
	if entry.stars > 0:
		parts.append("★ %s" % _short(entry.stars))
	if entry.downloads > 0:
		parts.append("↓ %s" % _short(entry.downloads))
	if entry.updated != "":
		parts.append(Kit.date(entry.updated))
	return "  ·  ".join(parts)


static func _short(n: int) -> String:
	return str(n) if n < 10000 else Kit.word("CL_THOUSANDS") % (n / 1000)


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
	if shell.pictures.get(url) != null:
		frame.texture = shell.pictures[url]
		return frame
	if shell.no_picture.has(url):
		return frame
	(_frames.get_or_add(url, []) as Array).append(frame)
	var loader := InkLoader.new(PICTURE_PATIENCE)
	frame.add_child(loader)
	loader.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shell.fetch_picture(entry)
	return frame


## A mod without a picture gets a cover of its own: a piece of a frame of the game, always the same for its name,
## sunk into ink, with its first letters.
func _draw_blank(frame: TextureRect, name: String) -> void:
	if frame.texture:
		return
	# Which frame, how close and where: bytes of the name's sum, so that names alike do not get covers alike.
	var sum := name.md5_buffer()
	var which: String = COVERS[sum[0] % COVERS.size()]
	shell.fetch_cover(which)
	var art: Texture2D = shell.covers[which]
	if art:
		var whole := art.get_size()
		var width_part := whole.x * (0.45 + 0.3 * sum[1] / 255.0)
		var part := Vector2(width_part, width_part * frame.size.y / maxf(frame.size.x, 1.0))
		# Towards the middle and low: the top of most frames is bare sky.
		var at := (whole - part) * Vector2(0.15 + 0.7 * sum[2] / 255.0, 0.55 + 0.4 * sum[3] / 255.0)
		frame.draw_texture_rect_region(art, Rect2(Vector2.ZERO, frame.size), Rect2(at, part), Color(0.5, 0.62, 0.74))
	else:
		# Only ink until it is read.
		frame.draw_rect(Rect2(Vector2.ZERO, frame.size), Color(UiStyle.ink, 0.6))
		if not shell.cover_came.is_connected(frame.queue_redraw):
			shell.cover_came.connect(frame.queue_redraw)
	# While its own picture is on its way there is a loader in the place of the letters.
	if frame.get_child_count() > 0:
		return
	var letters := HudStyle.monogram(name)
	var font := HudStyle.display()
	var height := int(frame.size.y * 0.46)
	var baseline := Vector2(frame.size.x * 0.06, frame.size.y * 0.86)
	var width := font.get_string_size(letters, HORIZONTAL_ALIGNMENT_LEFT, -1, height).x
	Ink.paint_slab(frame.get_canvas_item(), Rect2(Vector2(baseline.x, baseline.y + 4), Vector2(width, 4)),
		Color(UiStyle.spirit, 0.9), Vector2(3, 1), 1.0, sum[4] % 64)
	frame.draw_string_outline(font, baseline, letters, HORIZONTAL_ALIGNMENT_LEFT, -1, height, 10, Color(UiStyle.ink, 0.8))
	frame.draw_string(font, baseline, letters, HORIZONTAL_ALIGNMENT_LEFT, -1, height, UiStyle.bone)


func show_picture(url: String) -> void:
	for frame: Variant in _frames.get(url, []):
		if is_instance_valid(frame):
			(frame as TextureRect).texture = shell.pictures[url]
			Kit.clear(frame)
			Kit.appear(frame)
			(frame as TextureRect).queue_redraw()
	_frames.erase(url)


func _show(id: String) -> void:
	if id == _shown:
		return
	_shown = id
	for other: String in _rows:
		(_rows[other].get_meta("edge") as Control).visible = other == id
	_fill_detail()
	to_top(_detail_scroll)


# --- The installed ----------------------------------------------------------------

func _fill_installed(mine: Array, gradually: bool = false) -> void:
	_rows = {}
	if mine.is_empty():
		_grid.add_child(Kit.wrapped(Kit.word("CL_NO_MODS" if Mods.discovered.size() <= 1 else "CL_NOTHING_FOUND"),
			18, UiStyle.text_dim))
		return
	var problems := app.mod_problems()
	var steps: Array[Callable] = []
	for info: ModInfo in mine:
		steps.append(func() -> void:
			var row := _installed_row(info, problems)
			_grid.add_child(row)
			if gradually:
				_came(info.id, row, _rows[info.id]))
	_fill_with(steps, gradually)


func _installed_row(info: ModInfo, problems: Dictionary) -> Control:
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
	return row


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
	_detail.add_child(_theirs(Kit.wrapped(str(entry.name), 26)))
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
	_detail.add_child(_theirs(Kit.wrapped("  ·  ".join(facts), 15, UiStyle.text_dim)))
	var standing := PackedStringArray([Kit.word("CL_OFFICIAL_LONG" if entry.official else "CL_COMMUNITY_LONG")])
	if entry.stars > 0:
		standing.append("★ %s" % _short(entry.stars))
	if entry.downloads > 0:
		standing.append(Kit.word("CL_DOWNLOADS") % _short(entry.downloads))
	_detail.add_child(Kit.wrapped("  ·  ".join(standing), 15, UiStyle.spirit if entry.official else UiStyle.gold))

	var buttons := HFlowContainer.new()
	buttons.add_theme_constant_override("h_separation", 10)
	buttons.add_theme_constant_override("v_separation", 8)
	_detail.add_child(buttons)
	var state := ModStore.state(entry)
	if state == "available" or state == "update":
		var words := "CL_PHASE_DOWNLOADING" if app.mod_busy == entry.id else \
			"CL_UPDATE" if state == "update" else "CL_INSTALL"
		var install := Kit.primary(Kit.word(words), func() -> void: _install(entry.id), 28)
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
	_detail.add_child(_theirs(Kit.wrapped(ModStore.describe(entry, _language()), 16, Color(UiStyle.bone, 0.88))))
	_adds(entry)
	_needs(shown_version)
	var tags: Array = entry.tags + entry.auto_tags
	if not tags.is_empty():
		_detail.add_child(_theirs(Kit.wrapped(Kit.word("CL_TAGS") % ", ".join(tags.map(func(t: String) -> String:
			return tag_name(t))), 14, UiStyle.text_dim)))
	if str(shown_version.get("notes", "")) != "":
		_detail.add_child(Kit.caption(Kit.word("CL_VERSION_NOTES") % str(shown_version.version), 18))
		# Their words: a plain label, so that nothing in them is read as markup.
		_detail.add_child(_theirs(Kit.wrapped(str(shown_version.notes), 15, Color(UiStyle.bone, 0.8))))
	if entry.versions.size() > 1:
		var others: Array = entry.versions.map(func(v: Dictionary) -> String: return str(v.version))
		_detail.add_child(Kit.wrapped(Kit.word("CL_ALL_VERSIONS") % ", ".join(others), 14, UiStyle.text_dim))
	if entry.repo != "":
		var repo: String = entry.repo.get_slice("@", 0)
		_detail.add_child(_theirs(Kit.wrapped("github.com/" + repo, 14, UiStyle.text_dim)))
		var page := Kit.quiet(Kit.word("CL_OPEN_PAGE"), func() -> void: OS.shell_open("https://github.com/" + repo), 18)
		page.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		_detail.add_child(key(page, "page"))


## What the pack really brings, as the crawler read it: "3 items, 1 enemy; effects: burning, slowness".
func _adds(entry: Dictionary) -> void:
	var contents: Dictionary = entry.contents
	if contents.is_empty():
		return
	var parts := PackedStringArray()
	var things := PackedStringArray()
	for kind: String in ADDS:
		if contents.adds.has(kind):
			things.append(counted(int(contents.adds[kind]), Kit.word("CL_ADDS_" + kind.to_upper())))
	if not things.is_empty():
		parts.append(", ".join(things))
	if not contents.effects.is_empty():
		parts.append(Kit.word("CL_EFFECTS") % ", ".join(contents.effects.map(func(id: String) -> String:
			return tag_name(id.replace("_", "-")))))
	if contents.overrides:
		parts.append(Kit.word("CL_OVERRIDES"))
	if parts.is_empty():
		return
	_detail.add_child(Kit.caption(Kit.word("CL_WHAT_ADDS"), 18))
	_detail.add_child(_theirs(Kit.wrapped("\n".join(parts), 15, Color(UiStyle.bone, 0.85))))


## "3 предмета": `forms` are "предмет|предмета|предметов", or "item|items" in a language with two.
static func counted(n: int, forms: String) -> String:
	var words := forms.split("|")
	var at := 0 if n == 1 else 1
	if words.size() == 3:
		var tens := n % 100
		var ones := n % 10
		at = 0 if ones == 1 and tens != 11 else 1 if ones >= 2 and ones <= 4 and (tens < 12 or tens > 14) else 2
	return "%d %s" % [n, words[mini(at, words.size() - 1)]]


## Installs a mod of the catalogue; before the first install of one that is not the game's own, with what it needs,
## the player is told whose word it is trusted on.
func _install(id: String) -> void:
	var whose: Array = []
	for item: Array in ModStore.plan(app.catalogue.mods, id).items:
		var entry: Dictionary = item[0]
		if not entry.official:
			var repo: String = entry.repo.get_slice("@", 0)
			whose.append([repo if repo != "" else str(entry.id), str(entry.name)])
	_trusting(whose, func() -> void: app.install_mod(id))


## Runs `action` once the player has been told about each of `whose` ([key kept in the settings, name]) that they
## have not been told about before.
func _trusting(whose: Array, action: Callable) -> void:
	var fresh := whose.filter(func(w: Array) -> bool: return w[0] not in Prefs.values.trusted_mods)
	if fresh.is_empty():
		action.call()
		return
	var names := ", ".join(fresh.map(func(w: Array) -> String:
		return "«%s» (%s)" % [w[1], w[0]] if w[1] != w[0] else str(w[0])))
	Dialog.ask(shell, Kit.word("CL_TRUST_TITLE"), Kit.word("CL_TRUST_ASK") % names, Kit.word("CL_INSTALL"),
		func() -> void:
			Prefs.set_value("trusted_mods", Prefs.values.trusted_mods + fresh.map(func(w: Array) -> String: return w[0]))
			action.call())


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
			var update := Kit.primary(Kit.word("CL_UPDATE"), func() -> void: _install(info.id), 24)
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
		var text := field.text.strip_edges()
		if text == "":
			return
		var parts := text.trim_prefix("https://").trim_prefix("github.com/").get_slice("@", 0).split("/", false)
		var repo := "%s/%s" % [parts[0], parts[1].trim_suffix(".git")] if parts.size() >= 2 else text
		var theirs := parts.size() >= 2 and parts[0].to_lower() != ClientConfig.repo.get_slice("/", 0).to_lower()
		_trusting([[repo, repo]] if theirs else [], func() -> void: app.install_repo(text))
	field.text_submitted.connect(func(_t: String) -> void: take.call())
	row.add_child(key(field, "repo"))
	var button := Kit.button(Kit.word("CL_INSTALL"), take, 20)
	button.disabled = app.mod_busy != ""
	row.add_child(key(button, "repo_install"))
	_detail.add_child(row)
	_detail.add_child(key(Kit.quiet(Kit.word("CL_MODS_FOLDER"), func() -> void:
		DirAccess.make_dir_recursive_absolute(ClientConfig.mods_dir())
		OS.shell_show_in_file_manager(ClientConfig.mods_dir()), 18), "mods_folder"))
