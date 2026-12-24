extends "res://tests/lib/case.gd"
## A tour of every screen and state of the client, built on releases made for it. Headless it checks that each can be
## built and keeps no script error; drawn without a window (SHOTS=dir tools/test.sh screens) it also saves a
## picture of each, to be looked at.

const PLANETS := """## Планеты и подземелья
- Новая планета с подъёмниками и паромами
- Ледяные пещеры: светильники, обвалы, **три новых врага**
- Переработаны сундуки: цена растёт заметно медленнее

## Исправлено
- Игра больше не подвисает при появлении босса
- Паутина копейщика не остаётся в воздухе после смерти цели"""
const NAMES := "- У героев появились имена\n- Перелёт между планетами идёт в отсеке корабля\n- Наборы карт выбирает хост в лобби"
const TRIAL := "Тестовая сборка: новые эффекты мага и **режим испытаний**.\n\n- Возможны ошибки\n- Сохранения обычной версии копируются перед запуском"

var app: App
var shell: Shell
var shots := ""
var view: SubViewport
var _base: PackedByteArray
## The language of the tour (--lang=ru or en); one part of it is shown in the other.
var _lang := "ru"


func run() -> void:
	var net := root.get_node("Net")
	shots = str(net.args.get("shots", ""))
	view = _viewport(str(net.args.get("size", "1920x1080")))
	_lang = str(net.args.get("lang", "ru"))
	_publish_all()
	Prefs.set_value("language", _lang)
	Lang.load_all()
	Prefs.set_value("on_launch", "stay")
	app = App.new()
	view.add_child(app)
	shell = Shell.new()
	shell.app = app
	view.add_child(shell)
	await settle(0.3)
	await shot("00_start")
	app.refresh()
	await until(func() -> bool: return not app.refreshing and not app.fetching_mods, 20.0, "lists")
	await settle(0.6)
	eq(app.versions().size(), 4, "four versions")
	await shot("01_home_first_run")

	set_faults({"rate": 4_000_000})
	app.select("0.10.0")
	app.install("0.10.0")
	await until(func() -> bool: return app.progress().get("received", 0) > 9_000_000, 40.0, "download under way")
	await shot("02_home_downloading")
	app.pause()
	await until(func() -> bool: return not app.busy(), 20.0, "paused")
	await settle(0.4)
	check(Library.has_part("0.10.0"), "a part is kept")
	await shot("03_home_paused")
	set_faults({})
	app.install("0.10.0")
	await until(func() -> bool: return not app.busy(), 60.0, "installed")
	eq(app.selected(), "0.10.0", "what was installed is chosen")
	await settle(0.5)
	await shot("04_home_update_offered")

	app.install("0.11.0")
	await until(func() -> bool: return not app.busy(), 60.0, "updated")
	await settle(7.0 if shots != "" else 0.1)
	await shot("05_home_ready")
	shell.background.show_frame("warden")
	await settle(0.3)
	await shot("05b_home_ready_warden")
	shell.background.show_frame("face")
	await settle(0.3)
	await shot("05c_home_ready_face")
	shell.background.show_frame("towers")

	set_faults({"rate": 4_000_000})
	app.install("0.12.0-test1")
	await until(func() -> bool: return app.progress().get("received", 0) > 3_000_000 or not app.busy(), 40.0, "second")
	await settle(0.2)
	await shot("06a_home_other_download")
	shell.open("versions")
	await until(func() -> bool: return app.progress().get("received", 0) > 6_000_000 or not app.busy(), 40.0, "second")
	await settle(0.4)
	await shot("06_versions_downloading")
	app.pause()
	await until(func() -> bool: return not app.busy(), 20.0, "paused again")
	set_faults({})
	var page := shell.page as VersionsPage
	page._show("0.9.0")
	await settle(0.4)
	await shot("07_versions_not_installed")
	page._show("0.10.0")
	await settle(0.4)
	await shot("08_versions_installed")
	page._ask_delete("0.10.0")
	await settle(0.5)
	await shot("09_delete_dialog")
	_close_dialogs()

	shell.open("mods")
	await settle(1.5)
	await shot("10_mods_catalogue")
	await _search_tour(shell.page as ModsPage)
	var mods := shell.page as ModsPage
	mods._show("example_hook")
	await settle(0.3)
	mods._show("example_relay")
	await settle(0.4)
	await shot("11_mods_needs")
	mods._show("example_future")
	await settle(0.4)
	await shot("12_mods_incompatible")
	app.install_mod("example_relay")
	await until(func() -> bool: return app.mod_busy == "", 30.0, "mod installed")
	app.install_mod("example_necromancer")
	await until(func() -> bool: return app.mod_busy == "", 30.0, "second mod")
	app.install_mod("example_hook")
	await until(func() -> bool: return app.mod_busy == "", 30.0, "third mod")
	await settle(0.5)
	eq(Mods.discovered.size(), 5, "the base game and four mods")
	await shot("13_mods_installed_tags")
	# Without what it needs, one cannot run.
	app.set_mod_enabled("example_looks", false)
	mods._tab = "installed"
	mods._shown = "example_relay"
	ModLibrary.save_profile("Всё сразу")
	ModLibrary.save_profile("Без некроманта")
	mods.refresh()
	await settle(6.5 if shots != "" else 0.1)
	await shot("14_mods_mine_problem")
	eq(app.mod_problems().size(), 1, "one cannot run")

	shell.open("home")
	await settle(0.6)
	await shot("15_home_mod_warning")
	app.set_mod_enabled("example_looks", true)

	shell.open("settings")
	await settle(0.6)
	await shot("16_settings")

	shell.open("home")
	write_text(work.path_join("exit_code.txt"), "0")
	eq(app.play("0.11.0"), "", "it starts")
	await settle(0.5)
	await shot("17_game_running")
	await until(func() -> bool: return not app.launcher.is_running(), 20.0, "the game ends")
	await settle(0.4)

	write_text(work.path_join("exit_code.txt"), "1")
	app.play("0.11.0")
	await until(func() -> bool: return not app.launcher.is_running(), 20.0, "it crashes")
	await settle(0.5)
	await shot("18_crash")
	_close_dialogs()

	# A newer client, and no more of the hourly allowance.
	publish("1.1.0", 9, {"client": true})
	app.refresh()
	await until(func() -> bool: return not app.refreshing and not app.fetching_mods, 20.0, "lists again")
	await settle(0.5)
	var update := _update_window()
	check(update != null and update.step == "offer", "the newer client is offered in a window")
	await shot("19_client_offered")
	set_faults({"rate": 1_000_000})
	update.start()
	await until(func() -> bool: return app.progress().get("received", 0) > 1_200_000, 40.0, "the client's download")
	await settle(0.3)
	await shot("19b_client_loading")
	update.close()
	await settle(0.3)
	await shot("19c_client_loading_hidden")
	set_faults({})
	await until(func() -> bool: return app.client_ready != "", 60.0, "the client is there")
	await settle(0.5)
	check(_update_window() != null and _update_window().step == "ready", "the restart is asked for")
	await shot("19d_client_ready")
	_update_window()._failed("ERR_OFFLINE")
	await settle(0.3)
	await shot("19e_client_failed")
	_close_dialogs()
	await settle(0.3)
	eq(_update_window(), null, "put off")
	await shot("19f_client_ready_note")
	set_faults({"rate_limit": true, "status": {"versions.json": 404, "client.json": 404}})
	shell.open("versions")
	app.refresh()
	await until(func() -> bool: return not app.refreshing and not app.fetching_mods, 20.0, "limited")
	await settle(0.5)
	check(str(app.index.error).begins_with("ERR_RATE_LIMIT"), "rate limit: " + str(app.index.error))
	await shot("20_rate_limit")
	set_faults({})

	var web := ClientConfig.web
	var api := ClientConfig.api
	ClientConfig.web = "http://127.0.0.1:9"
	ClientConfig.api = "http://127.0.0.1:9"
	shell.open("home")
	app.refresh()
	await until(func() -> bool: return not app.refreshing and not app.fetching_mods, 30.0, "no network")
	await settle(0.5)
	check(app.offline(), "offline: " + str(app.index.error))
	eq(app.versions().size(), 4, "the saved list stays")
	await shot("21_home_offline")
	shell.open("versions")
	await settle(0.5)
	await shot("21b_versions_offline")
	shell.open("mods")
	await settle(0.5)
	await shot("21c_mods_offline")
	# Offline with no list kept, and a list with nothing in it: the first run has to say why it is empty.
	var kept := app.index
	var records := app.records
	app.records = []
	app.index = {"versions": [], "client": {}, "source": "none", "error": "ERR_OFFLINE"}
	shell.rebuild("home")
	await settle(0.5)
	await shot("21d_first_run_offline")
	app.index = {"versions": [], "client": {}, "source": "index", "error": ""}
	app.changed.emit()
	await settle(0.5)
	await shot("21e_nothing_released")
	app.index = kept
	app.records = records
	shell.rebuild("home")
	ClientConfig.web = web
	ClientConfig.api = api
	app.refresh()
	await until(func() -> bool: return not app.refreshing and not app.fetching_mods, 20.0, "back")

	await _trouble_shots()

	Lang.set_language("en" if _lang == "ru" else "ru")
	shell.rebuild()
	await settle(0.6)
	await shot("22_home_english")
	shell.open("mods")
	await settle(0.8)
	await shot("23_mods_english")
	Lang.set_language(_lang)
	Prefs.set_value("text_scale", 1.3)
	shell.rebuild("versions")
	await settle(0.6)
	await shot("24_versions_large_text")
	shell.rebuild("settings")
	await settle(0.6)
	await shot("25_settings_large_text")
	Prefs.set_value("text_scale", 1.0)
	shell.rebuild("home")
	await settle(0.4)

	# The gamepad: its frame and its hint, and the shoulder buttons turn the pages.
	_press(JOY_BUTTON_DPAD_RIGHT)
	await settle(0.5)
	await shot("26_gamepad_home")
	_press(JOY_BUTTON_RIGHT_SHOULDER)
	await settle(0.5)
	eq(shell.current, "versions", "RB turns the page")
	_press(JOY_BUTTON_DPAD_DOWN)
	await settle(0.5)
	check(view.gui_get_focus_owner() != null, "the pad has a place")
	await shot("27_gamepad_versions")
	_press(JOY_BUTTON_B)
	await settle(0.3)
	eq(shell.current, "home", "B goes back")

	# As shipped, with no repository set: first with what is installed, then as a first run.
	ClientConfig.repo = ""
	app.index = ReleaseIndex.cached()
	app.catalogue = ModStore.cached()
	shell.rebuild("home")
	await settle(0.6)
	await shot("28_no_address_home")
	shell.open("versions")
	await settle(0.5)
	await shot("29_no_address_versions")
	shell.open("mods")
	await settle(0.5)
	await shot("30_no_address_mods")
	for record: Dictionary in app.records.duplicate():
		app.remove_version(record.version)
	shell.open("home")
	await settle(0.5)
	await shot("31_no_address_first_run")


## What goes wrong, and what waits: a download that arrives broken, one that breaks off, a check of an installed
## version that fails, a mod downloaded under a running game, and a second copy of the client.
func _trouble_shots() -> void:
	app.select("0.9.0")
	shell.open("home")
	set_faults({"corrupt": {"direction-down-0.9.0-linux--direction-down.pck": {}}})
	app.install("0.9.0")
	await until(func() -> bool: return not app.busy(), 60.0, "a broken download")
	await settle(0.6)
	check(app.failures.has("0.9.0"), "it failed: %s" % [app.failures])
	await shot("32_home_broken_download")
	shell.open("versions")
	(shell.page as VersionsPage)._show("0.9.0")
	await settle(0.6)
	await shot("33_versions_broken_download")
	set_faults({})
	app.discard("0.9.0")

	app.select("0.11.0")
	shell.open("home")
	set_faults({"status": {"manifest.json": 500}})
	app.install("0.11.0", true)
	await until(func() -> bool: return not app.busy(), 60.0, "a check that fails")
	set_faults({})
	await settle(0.6)
	check(app.failures.has("0.11.0"), "the check failed")
	await shot("34_home_check_failed")
	app.failures.clear()

	# A game an earlier client started runs on.
	app.launcher.pid = OS.create_process("/bin/sleep", ["120"])
	app.launcher.adopted = true
	app.launcher.version = "0.11.0"
	app.launcher._program = "sleep"
	app.launcher._alive = true
	app._was_running = true
	app.changed.emit()
	await settle(0.6)
	await shot("35_home_game_running")
	shell.open("mods")
	var mods := shell.page as ModsPage
	await settle(0.4)
	app.install_mod("example_dungeon")
	await until(func() -> bool: return app.mod_busy == "", 30.0, "downloaded under the game")
	mods._show("example_dungeon")
	await settle(0.8)
	await shot("36_mods_waiting")
	mods._tab = "installed"
	mods._shown = ""
	mods.refresh()
	await settle(0.6)
	await shot("37_mods_mine_game_running")
	shell.open("versions")
	(shell.page as VersionsPage)._show("0.11.0")
	await settle(0.6)
	await shot("38_versions_game_running")
	app.remove_version("0.11.0")
	await settle(0.4)
	await shot("39_delete_while_running")
	OS.kill(app.launcher.pid)
	await until(func() -> bool: return not app._was_running, 20.0, "that game ends")
	await settle(0.5)
	eq(ModStore.waiting(), [], "what waited is in place")

	var second := AlreadyOpen.new()
	view.add_child(second)
	await settle(0.6)
	await shot("40_already_open")
	view.remove_child(second)
	second.queue_free()


## The catalogue's search: the groups of tags, words, the order, nothing found and a community mod.
func _search_tour(mods: ModsPage) -> void:
	mods._open = "mechanic"
	mods._fill_list()
	await settle(0.3)
	await shot("10b_mods_group_open")
	mods._toggle_tag("grapple")
	eq(mods._result.found.size(), 2, "two with a grapple")
	await settle(0.4)
	await shot("10c_mods_tag_chosen")
	mods._open = "order"
	mods._fill_list()
	await settle(0.3)
	await shot("10d_mods_order")
	eq(mods.back(), true, "back closes the choices")
	eq(mods._open, "", "closed")
	mods._toggle_tag("grapple")
	mods._search.text = "замороска"
	mods._typed()
	eq(mods._result.found.size(), 1, "found with a mistake")
	eq(mods._shown, "frost_lantern", "and shown")
	await settle(0.6)
	await shot("10e_mods_typed")
	mods._install("frost_lantern")
	await settle(0.4)
	check(shell.get_children().any(func(c: Node) -> bool: return c is Dialog), "asked about a community mod")
	await shot("10f_mods_trust")
	_close_dialogs()
	eq(Mods.find("frost_lantern"), null, "not installed without a yes")
	mods._toggle_tag("boss")
	eq(mods._result.found.size(), 0, "nothing")
	await settle(0.3)
	await shot("10g_mods_nothing")
	var drop := mods._controls(mods._grid).filter(func(c: Control) -> bool:
		return c.get_meta("key", "") == "drop")
	eq(drop.size(), 1, "an offer to drop a filter")
	if drop.size() == 1:
		(drop[0] as Button).pressed.emit()
	eq(mods._result.found.size(), 1, "and it finds")
	mods._search.clear()
	mods._tags = []
	mods._refilter()
	# The gamepad alone: open a group, step into it, take a tag, leave.
	mods._focus_key(mods._groups, "group_mechanic")
	_press(JOY_BUTTON_A)
	await settle(0.3)
	eq(mods._open, "mechanic", "A opens the group")
	_press(JOY_BUTTON_DPAD_DOWN)
	await settle(0.3)
	var held := view.gui_get_focus_owner()
	check(held != null and mods._choices.is_ancestor_of(held), "down goes into the choices")
	_press(JOY_BUTTON_A)
	await settle(0.3)
	eq(mods._tags.size(), 1, "A takes the tag")
	held = view.gui_get_focus_owner()
	check(held != null and mods._choices.is_ancestor_of(held), "and the focus stays on it")
	_press(JOY_BUTTON_B)
	await settle(0.3)
	eq(mods._open, "", "B closes the choices")
	eq(shell.current, "mods", "and stays on the page")
	held = view.gui_get_focus_owner()
	eq(str(held.get_meta("key", "")) if held else "", "group_mechanic", "on the button that opened them")
	mods._tags = []
	mods._search.grab_focus()
	mods._search.text = "крюк"
	mods._search.text_submitted.emit("крюк")
	await settle(0.3)
	held = view.gui_get_focus_owner()
	check(held != null and mods._grid.is_ancestor_of(held), "Enter in the search goes to the first found")
	mods._search.clear()
	mods._refilter()
	# The largest text, with the choices open: everything still has its place.
	Prefs.set_value("text_scale", 1.5)
	shell.rebuild("mods")
	await settle(0.6)
	mods = shell.page as ModsPage
	mods._open = "kind"
	mods._toggle_tag("item")
	await settle(0.5)
	await shot("10h_mods_large_text")
	Prefs.set_value("text_scale", 1.0)
	shell.rebuild("mods")
	await settle(0.6)


func _press(button: JoyButton) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = button
		event.pressed = pressed
		view.push_input(event)


func _update_window() -> UpdateWindow:
	for child in shell.get_children():
		if child is UpdateWindow and not child.is_queued_for_deletion():
			return child
	return null


func _close_dialogs() -> void:
	for child in shell.get_children():
		if child is Dialog:
			child.close()


## A viewport of a window's size, scaled as the client's window is (canvas_items, expand, 1280x720): the tour
## needs no window, and has any size it likes.
func _viewport(size: String) -> SubViewport:
	var parts := size.split("x")
	var out := SubViewport.new()
	out.size = Vector2i(int(parts[0]), int(parts[1]))
	var scale := minf(out.size.x / 1280.0, out.size.y / 720.0)
	out.size_2d_override = Vector2i((Vector2(out.size) / scale).round())
	out.size_2d_override_stretch = true
	out.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(out)
	return out


func settle(seconds: float) -> void:
	await pause_for(seconds)


func shot(name: String) -> void:
	if shots == "":
		return
	await RenderingServer.frame_post_draw
	view.get_texture().get_image().save_png(shots.path_join(name + ".png"))
	print("shot " + name)


# --- What it is shown --------------------------------------------------------------

func _publish_all() -> void:
	seed(7)
	_base = Crypto.new().generate_random_bytes(36 << 20)
	_release("0.9.0", 0, "Первый релиз для клиента", "- Два героя и три планеты\n- Моды из GitHub", "2026-12-18")
	_release("0.10.0", 1, "Имена и перелёт", NAMES, "2026-12-21")
	_release("0.11.0", 2, "Планеты и подземелья", PLANETS, "2026-12-24")
	_release("0.12.0-test1", 3, "Испытания", TRIAL, "2026-12-24")
	_publish_mods()


## A version whose pack is tens of megabytes, most of them the same in every version, as a real game's are.
func _release(version: String, revision: int, title: String, notes: String, date: String) -> void:
	var folder := work.path_join("exports/" + version)
	make_export(folder, revision, "sleep 2")
	var data := _base.duplicate()
	var own := Crypto.new().generate_random_bytes((2 + revision) << 20)
	make_pck(folder.path_join("direction-down.pck"), {"res://data/base.bin": data, "res://data/own.bin": own})
	write_text(work.path_join("notes.txt"), notes)
	var tag := "v" + version
	var error := ReleaseBuilder.build({"version": version, "linux": folder, "out": repo_dir().path_join(tag),
		"tag": tag, "notes": work.path_join("notes.txt"), "title": title, "date": date, "mod-api": "1.20",
		"core-version": "0.1.0", "index": repo_dir().path_join("index")})
	check(error == "", "release %s builds: %s" % [version, error])


func _publish_mods() -> void:
	var list := [
		["example_relay", "Ретранслятор", "1.0.0", "1.16", ["mode", "map", "defense", "waves"], "ring",
			"Другой способ победить: планета без босса, где держат три маяка, пока корабль набирает заряд.",
			{"example_looks": "1.0"}],
		["example_looks", "Облики", "1.2.0", "1.18", ["look"], "face", "Новые расцветки героев и их следов.", {}],
		["example_necromancer", "Некромант", "1.0.0", "1.18", ["ability", "item", "summon", "mind-control"], "swarm",
			"Колокол поднимает убитого врага служить вам, нить на десять секунд переманивает живого.", {}],
		["example_hook", "Крюк-кошка", "1.4.0", "1.1", ["ability", "grapple", "movement"], "climb",
			"Зацепиться за что угодно и долететь: по башням, уступам и даже по крупным врагам.", {}],
		["example_boss_rush", "Череда боссов", "1.0.0", "1.18", ["boss", "mode", "boss-rush"], "warden",
			"Два босса игры по очереди, потом оба сразу, с передышками между боями.", {}],
		["example_dungeon", "Подземелье", "0.3.0", "1.18", ["map", "planet", "puzzle"], "towers",
			"Планета из залов и коридоров под землёй.", {}],
		["example_future", "Мод из будущего", "2.0.0", "1.25", ["enemy"], "lineup",
			"Написан для следующей версии игры: в этой не запустится.", {}],
		["example_shock", "Шоковый наконечник", "1.0.0", "1.0", ["item", "shock", "chain-lightning"], "",
			"Предмет: удары иногда бьют молнией соседних врагов.", {}],
		["frost_lantern", "Frostbite Lantern", "1.3.0", "1.18", ["item", "freeze", "slow", "lantern"], "face",
			"Фонарь, чей свет студит врагов вокруг, пока не заморозит.", {}],
		["sky_tether", "Небесный трос", "0.4.0", "1.18", ["ability", "grapple", "flight"], "climb",
			"Трос между двумя точками: по нему можно катиться и стрелять на ходу.", {}]]
	# What a list made by the crawler says beside: who made it, how it is liked, what the pack really adds.
	var more := {
		"example_relay": {"downloads": 340, "contents": {"adds": {"mode": 1, "map": 3}, "effects": []}},
		"example_necromancer": {"downloads": 1210, "featured": true,
			"contents": {"adds": {"ability": 2, "item": 2}, "effects": ["mind-control"]}},
		"example_hook": {"downloads": 2450, "stars": 6, "auto_tags": ["item"],
			"contents": {"adds": {"ability": 1, "item": 1}, "effects": []}},
		"example_shock": {"downloads": 75, "contents": {"adds": {"item": 1}, "effects": ["shock"], "overrides": true}},
		"frost_lantern": {"official": false, "repo": "moss-lantern/direction-down-frostbite", "stars": 41,
			"downloads": 530, "author": "moss lantern", "created": "2026-12-20", "updated": "2026-12-23",
			"contents": {"adds": {"item": 3, "enemy": 1}, "effects": ["freeze", "slow"]},
			"description": {"ru": "Фонарь, чей свет студит врагов вокруг, пока не заморозит.",
				"en": "A lantern whose light chills the enemies around until they freeze."}},
		"sky_tether": {"official": false, "repo": "tin-orchard/sky-tether", "stars": 3, "downloads": 12,
			"author": "Tin Orchard", "created": "2026-12-22", "contents": {"adds": {"ability": 1}, "effects": []}},
	}
	var packs := work.path_join("packs")
	var meta_dir := work.path_join("meta")
	DirAccess.make_dir_recursive_absolute(meta_dir)
	var meta := {}
	for mod: Array in list:
		var id: String = mod[0]
		make_pck(packs.path_join(id + ".pck"), {
			"res://mods/%s/mod.json" % id: JSON.stringify({"id": id, "name": mod[1], "version": mod[2],
				"api": mod[3], "author": "Direction Down", "requires": mod[7], "description": mod[6]}).to_utf8_buffer(),
			"res://mods/%s/main.gd" % id: "extends ModBase\n".to_utf8_buffer()})
		meta[id] = {"tags": mod[4], "description": {"ru": mod[6], "en": mod[1] + ": an example mod."},
			"repo": "owner/" + id, "official": true}
		meta[id].merge(more.get(id, {}), true)
		if mod[5] != "":
			var image := (load("res://art/%s.jpg" % mod[5]) as Texture2D).get_image()
			image.decompress()
			image.resize(640, 360, Image.INTERPOLATE_LANCZOS)
			image.save_jpg(meta_dir.path_join(id + ".jpg"), 0.85)
			meta[id]["picture"] = id + ".jpg"
	write_text(meta_dir.path_join("meta.json"), JSON.stringify(meta))
	var error := CatalogueBuilder.build({"packs": packs, "out": repo_dir().path_join("index"),
		"meta": meta_dir.path_join("meta.json"), "date": "2026-12-24"})
	check(error == "", "the catalogue: " + error)
