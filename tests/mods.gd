extends "res://tests/lib/case.gd"
## The catalogue, judged against the chosen game's API: installing with what a mod needs, updates, a bad pack, removing,
## a mod too new for an old game, and installing from a repository the way the game's menu does.

var app: App
var notices: Array = []


func run() -> void:
	publish("0.1.0", 1, {"mod_api": "1.10"})
	publish("0.2.0", 2, {"mod_api": "1.20"})
	add_mods([mod("base_lib", "1.0.0", "1.10"), mod("sparks", "1.0.0", "1.10", {"base_lib": "1.0"})])
	add_mods([mod("sparks", "1.1.0", "1.20", {"base_lib": "1.0"}), mod("newcomer", "1.0.0", "1.20"),
		mod("broken", "1.0.0", "1.10")])
	# The catalogue promises one thing and the file is another.
	var catalogue := repo_dir().path_join("index/mods.json")
	var text := JsonFile.read(catalogue)
	for entry: Dictionary in text.mods:
		if entry.id == "broken":
			entry.versions[0].sha256 = "0".repeat(64)
	JsonFile.write(catalogue, text)

	app = App.new()
	app.notice.connect(func(key: String, args: Array, kind: String) -> void: notices.append([key, args, kind]))
	root.add_child(app)
	await app.refresh()
	await until(func() -> bool: return not app.fetching_mods, 20.0, "catalogue")
	eq(app.catalogue.mods.size(), 4, "four mods")

	# The old game: only what it can run.
	app.select("0.1.0")
	eq(ModRequirements.game_api, "1.10", "judged by the chosen version")
	eq(ModStore.state(ModStore.find(app.catalogue.mods, "newcomer")), "incompatible", "too new for it")
	eq(str(ModStore.best(ModStore.find(app.catalogue.mods, "sparks")).version), "1.0.0", "the version it can run")
	eq(ModStore.plan(app.catalogue.mods, "newcomer").error, "ERR_MOD_NO_VERSION|Newcomer", "said why not")

	await app.install_mod("sparks")
	eq(Mods.find("sparks").version, "1.0.0", "sparks")
	eq(Mods.find("base_lib").version, "1.0.0", "and what it needs")
	check(FileAccess.file_exists(ClientConfig.mods_dir().path_join("sparks.pck")), "in the shared folder")
	eq(ModStore.state(ModStore.find(app.catalogue.mods, "sparks")), "installed", "installed")

	# The newer game offers the newer version.
	app.select("0.2.0")
	eq(ModStore.state(ModStore.find(app.catalogue.mods, "sparks")), "update", "an update")
	await app.install_mod("sparks")
	eq(Mods.find("sparks").version, "1.1.0", "updated")
	eq(app.mod_problems(), {}, "all of them would start")

	# Back to the old game: the new mod does not start there, and says so; the game still starts.
	app.select("0.1.0")
	var problems := app.mod_problems()
	eq(problems.keys(), ["sparks"], "only the newer one is refused")
	eq(problems.get("sparks", [""])[0], "MODS_API_NEW", "for its API")
	await app.install("0.1.0")
	await until(func() -> bool: return not app.busy(), 60.0, "install")
	eq(app.play("0.1.0"), "", "the old game starts with it there")
	await until(func() -> bool: return not app._was_running, 20.0, "ends")

	app.select("0.2.0")
	notices.clear()
	await app.install_mod("broken")
	check(notices.any(func(n: Array) -> bool: return n[0] == "ERR_DAMAGED"), "a wrong file is refused: %s" % [notices])
	check(Mods.find("broken") == null, "and nothing is installed")
	check(not FileAccess.file_exists(ClientConfig.mods_dir().path_join("broken.pck.part")), "nor left behind")

	# Switching off, order, profiles kept where the game reads them.
	app.set_mod_enabled("base_lib", false)
	eq(app.mod_problems().get("sparks", [""])[0], "MODS_NEEDS_OFF", "what needs it says so")
	app.set_mod_enabled("base_lib", true)
	ModLibrary.save_profile("Mine")
	check(ModLibrary.profiles().has("Mine"), "a profile")
	var cfg := ConfigFile.new()
	cfg.load(ClientConfig.mods_cfg())
	eq(cfg.get_value("mods", "disabled", ["x"]), [], "the game's own mods.cfg")

	eq(ModStore.needed_by("base_lib"), ["Sparks"], "what would be left without it")
	app.remove_mod("sparks")
	check(Mods.find("sparks") == null, "removed")

	# By owner/repo, as the game's menu does it (ModDownloader, over the releases API).
	var release := mock.path_join("test/shock/v1.0.0")
	make_pck(release.path_join("zap.pck"), {"res://mods/zap/mod.json": JSON.stringify(
		{"id": "zap", "name": "Zap", "version": "1.0.0", "api": "1.0"}).to_utf8_buffer()})
	eq(await app.install_repo("https://github.com/test/shock"), true, "installed by name: %s" % [notices])
	eq(Mods.find("zap").version, "1.0.0", "zap")
	eq(ModLibrary.source_of(Mods.find("zap")), "test/shock@v1.0.0", "where it came from")


func mod(id: String, version: String, api: String, requires: Dictionary = {}) -> Dictionary:
	return {"id": id, "name": id.capitalize(), "version": version, "api": api, "requires": requires,
		"author": "Test"}


## Packs these and adds them to the catalogue.
func add_mods(list: Array) -> void:
	var packs := work.path_join("packs-%d" % Time.get_ticks_usec())
	for info: Dictionary in list:
		make_pck(packs.path_join(info.id + ".pck"), {
			"res://mods/%s/mod.json" % info.id: JSON.stringify(info).to_utf8_buffer(),
			"res://mods/%s/main.gd" % info.id: "extends ModBase\n".to_utf8_buffer()})
	eq(CatalogueBuilder.build({"packs": packs, "out": repo_dir().path_join("index")}), "", "the catalogue builds")
