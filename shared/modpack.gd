class_name Modpack
extends RefCounted
## The server's modpack (server.cfg) and what a client has to do to match the server.
##
## server.cfg is JSON:
## { "version": 1, "modpack": [ { "id": "my_mod", "repo": "owner/repo@v1.2.0", "side": "both" } ] }

const CONFIG_VERSION := 1
const ID_PATTERN := "^[a-z0-9_]+$"
const REPO_PATTERN := "^[A-Za-z0-9_-]+/[A-Za-z0-9_.-]+@[A-Za-z0-9_.+-]+$"


## Next to the server executable (build/server.cfg when running from the project), or --config=PATH.
static func config_path() -> String:
	if Net.has_arg("config"):
		return Net.arg("config")
	if OS.has_feature("editor"):
		return ProjectSettings.globalize_path("res://build/server.cfg")
	return OS.get_executable_path().get_base_dir().path_join("server.cfg")


## Returns {"mods": Array, "error": String}. A missing default config is an empty modpack.
static func load_config(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"mods": [], "error": "no such file: %s" % path if Net.has_arg("config") else ""}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY or typeof(data.get("modpack")) != TYPE_ARRAY:
		return {"mods": [], "error": "%s: expected {\"version\": 1, \"modpack\": [...]}" % path}
	if int(data.get("version", 0)) != CONFIG_VERSION:
		return {"mods": [], "error": "%s: unsupported config version, expected %d" % [path, CONFIG_VERSION]}
	var mods: Array = []
	for entry: Variant in data.modpack:
		if not is_valid_entry(entry):
			return {"mods": [], "error": "%s: bad modpack entry %s" % [path, JSON.stringify(entry)]}
		mods.append({"id": entry.id, "repo": entry.repo, "side": entry.side})
	return {"mods": mods, "error": ""}


## `mods` (entries of server.cfg) and with them those of `loaded` that it does not name but whose release is known: the
## mods menu and the client keep where a mod came from. So a friend of somebody who just pressed Play can get them too.
static func with_sources(mods: Array, loaded: Array) -> Array:
	var out := mods.duplicate()
	for info: ModInfo in loaded:
		if info.side != "both" or info.builtin or mods.any(func(e: Dictionary) -> bool: return e.id == info.id):
			continue
		var repo := ModLibrary.source_of(info)
		var entry := {"id": info.id, "repo": repo if "@" in repo else "%s@v%s" % [repo, info.version], "side": "both"}
		if is_valid_entry(entry):
			out.append(entry)
	return out


## Entries come from a config file or over the network; the id becomes a file name.
static func is_valid_entry(entry: Variant) -> bool:
	return typeof(entry) == TYPE_DICTIONARY \
		and _matches(ID_PATTERN, entry.get("id")) \
		and _matches(REPO_PATTERN, entry.get("repo")) \
		and entry.get("side") in ModInfo.SIDES


## What to do so the client's "both" mods equal the server's.
## required: the server's "id@version" list; modpack: the server's modpack entries.
## Returns:
##   mod_set: ids of the "both" mods to run with
##   download: modpack entries to fetch, each with the wanted "version"
##   enable / disable: signatures of installed mods switched on / off for this session
##   missing: signatures that cannot be obtained (joining is impossible)
static func plan(required: Array, modpack: Array) -> Dictionary:
	var out := {"mod_set": [], "download": [], "enable": [], "disable": [], "missing": []}
	for signature in required:
		var id := str(signature).get_slice("@", 0)
		var version := str(signature).get_slice("@", 1)
		var installed := Mods.find(id)
		var matches := installed != null and installed.version == version and installed.side == "both"
		if id == Mods.CORE_ID:
			if not matches:
				out.missing.append(signature)
			continue
		out.mod_set.append(id)
		# The very mod the server runs, but not for this game: a restart would refuse it again.
		if matches and not ModRequirements.api_problem(installed).is_empty():
			out.missing.append(signature)
			continue
		if matches:
			if not Mods.is_loaded(id):
				out.enable.append(signature)
			continue
		var found := modpack.filter(func(e: Variant) -> bool:
			return is_valid_entry(e) and e.id == id and e.side == "both")
		if found.is_empty() or (installed != null and installed.builtin):
			out.missing.append(signature)
		else:
			var entry: Dictionary = found[0].duplicate()
			entry.version = version
			out.download.append(entry)
	for info in Mods.loaded:
		if info.side == "both" and info.id != Mods.CORE_ID and info.id not in out.mod_set:
			out.disable.append(info.signature())
	return out


static func _matches(pattern: String, value: Variant) -> bool:
	return typeof(value) == TYPE_STRING and RegEx.create_from_string(pattern).search(value) != null
