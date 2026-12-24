extends "res://tests/lib/case.gd"
## The lists of the index release, which two repositories write: the game's versions.json and the client's client.json.
## Neither touches the other's, and either does without the other. And what a release says of the game: read from the
## exported game itself, not from the client's copies of its files.


func run() -> void:
	# The first client is released before the first game.
	publish("1.1.0", 1, {"client": true})
	var index := repo_dir().path_join("index")
	check(not FileAccess.file_exists(index.path_join("versions.json")), "a client's release writes no list of versions")
	var list := ReleaseIndex.fetch()
	eq([list.source, list.error, list.versions], ["index", "", []], "a client and no game yet")
	eq(str(list.client.get("version", "")), "1.1.0", "the client is there")
	eq(requests("/repos/").size(), 0, "the API is not asked")

	var own := FileAccess.get_file_as_bytes(index.path_join("client.json"))
	publish("0.1.0", 2)
	eq(FileAccess.get_file_as_bytes(index.path_join("client.json")), own, "a game's release leaves the client's list")
	var game := FileAccess.get_file_as_bytes(index.path_join("versions.json"))
	publish("1.2.0", 3, {"client": true})
	eq(FileAccess.get_file_as_bytes(index.path_join("versions.json")), game, "a client's release leaves the game's")
	list = ReleaseIndex.fetch()
	eq(list.versions.size(), 1, "the game")
	eq(str(list.client.get("version", "")), "1.2.0", "and the newest client")
	check(str(list.client.manifest).begins_with(ClientConfig.releases_url() + "client-v1.2.0/"), "at its address")
	eq(str(ReleaseIndex.cached().client.get("version", "")), "1.2.0", "both are kept")

	# While GitHub replaces a list it answers 404 for it: the versions known before stay.
	set_faults({"status": {"versions.json": 404}})
	list = ReleaseIndex.fetch()
	eq([list.error, list.versions.size(), str(list.client.get("version", ""))], ["", 1, "1.2.0"], "a list on its way")
	eq(ReleaseIndex.cached().versions.size(), 1, "and kept as well")
	set_faults({})

	# A client's list that cannot be read costs the offer of a newer client, not the game.
	for broken: String in ["{", "[]", "{\"format\": 1}", "{\"format\": 2, \"client\": {}}"]:
		write_text(index.path_join("client.json"), broken)
		list = ReleaseIndex.fetch()
		eq([list.error, list.versions.size(), list.client], ["", 1, {}], "client.json is " + broken)
	set_faults({"status": {"client.json": 500}})
	eq(ReleaseIndex.fetch().versions.size(), 1, "nor does an error of the server")
	set_faults({})
	Files.remove(index.path_join("client.json"))
	eq(ReleaseIndex.fetch().source, "index", "no client released: the index will do")
	write_text(index.path_join("versions.json"), "{")
	eq(ReleaseIndex.fetch().error, "ERR_MANIFEST", "the game's list is needed whole")

	_what_the_game_says()


func _what_the_game_says() -> void:
	var export_dir := work.path_join("exports/says")
	make_export(export_dir, 7)
	var out := work.path_join("says")
	var args := {"version": "0.9.0", "linux": export_dir, "out": out}
	check(ReleaseBuilder.build(args) != "", "a build that does not say its mod API is refused")
	var said := {
		"res://src/shared/mods/mod_requirements.gd": "class_name X\nconst API_VERSION := \"9.87\"\n".to_utf8_buffer(),
		"res://mods/core/mod.json": "{\"id\": \"core\", \"version\": \"0.9.1\"}".to_utf8_buffer()}
	make_pck(export_dir.path_join("direction-down.pck"), said)
	eq(ReleaseBuilder.build(args), "", "one that does is released")
	var manifest := JsonFile.read(out.path_join("manifest.json"))
	eq([manifest.mod_api, manifest.core_version], ["9.87", "0.9.1"], "with what the game says")
	args.merge({"mod-api": "1.5", "core-version": "0.2.0"})
	eq(ReleaseBuilder.build(args), "", "said by hand")
	manifest = JsonFile.read(out.path_join("manifest.json"))
	eq([manifest.mod_api, manifest.core_version], ["1.5", "0.2.0"], "that goes before it")
