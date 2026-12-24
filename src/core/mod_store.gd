class_name ModStore
## The mod catalogue (mods.json of the index release) and what the client does with it: judge each mod against the
## version of the game that is chosen, install it with what it needs, update and remove it. The rules of what runs
## with what are the game's own (ModRequirements), and so is the list of what is installed (Mods).

const CACHE := "mods.json"
const PICTURE_MOST := 4 * 1024 * 1024


## {"mods": [entries], "error", "source"}. Blocking.
static func fetch(cancelled: Callable = Callable()) -> Dictionary:
	if not ClientConfig.has_repo():
		return cached()
	var http := Http.new()
	http.cancelled = cancelled
	var url := ClientConfig.index_url("mods.json")
	var answer := http.fetch(url)
	http.close()
	var kept := ClientConfig.cache_dir().path_join(CACHE)
	var error := ""
	if answer.error == "":
		var data: Variant = JSON.parse_string(answer.body.get_string_from_utf8())
		if data is Dictionary and int(data.get("format", 0)) == 1 and data.get("mods") is Array:
			JsonFile.write(kept, {"mods": data.mods, "base": url})
			return {"mods": clean(data.mods, url), "error": "", "source": "index"}
		error = "ERR_MANIFEST"
	else:
		error = ReleaseIndex.error_of(answer)
	var result := cached()
	result.error = error
	return result


static func cached() -> Dictionary:
	var data := JsonFile.read(ClientConfig.cache_dir().path_join(CACHE))
	if not ClientConfig.has_repo() or not data.get("mods") is Array:
		return {"mods": [], "error": "", "source": "none"}
	return {"mods": clean(data.mods, str(data.get("base", ""))), "error": "", "source": "cache"}


## Only what is well formed, with whole addresses, versions newest first.
static func clean(list: Array, base: String) -> Array:
	var out: Array = []
	var id_pattern := RegEx.create_from_string(Modpack.ID_PATTERN)
	for raw: Variant in list:
		if not raw is Dictionary or id_pattern.search(str(raw.get("id", ""))) == null or str(raw.id) == Mods.CORE_ID:
			continue
		var versions: Array = []
		for v: Variant in raw.get("versions", []):
			if v is Dictionary and str(v.get("version", "")) != "" and str(v.get("url", "")) != "" \
					and str(v.get("sha256", "")).length() == 64:
				var version: Dictionary = v.duplicate()
				version.url = ClientConfig.resolve(str(v.url), base)
				versions.append(version)
		if versions.is_empty():
			continue
		versions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return VersionOrder.newer(str(a.version), str(b.version)))
		var entry: Dictionary = raw.duplicate()
		entry.versions = versions
		for key: String in ["name", "author", "repo", "side", "picture"]:
			entry[key] = str(entry.get(key, ""))
		if entry.name == "":
			entry.name = entry.id
		if entry.picture != "":
			entry.picture = ClientConfig.resolve(entry.picture, base)
		if not entry.get("tags") is Array:
			entry.tags = []
		out.append(entry)
	return out


static func find(mods: Array, id: String) -> Dictionary:
	for entry: Dictionary in mods:
		if entry.id == id:
			return entry
	return {}


static func describe(entry: Dictionary, language: String) -> String:
	var text: Variant = entry.get("description", "")
	if text is Dictionary:
		return str(text.get(language, text.get("ru", "" if text.is_empty() else text.values()[0])))
	return str(text)


## A version of a catalogue entry as the mod it would be, for the rules.
static func info_of(entry: Dictionary, version: Dictionary) -> ModInfo:
	var info := ModInfo.new()
	info.id = entry.id
	info.name = entry.name
	info.version = str(version.version)
	info.api = str(version.get("api", ""))
	info.side = str(entry.side) if entry.side in ModInfo.SIDES else "both"
	info.requires = version.requires if version.get("requires") is Dictionary else {}
	info.conflicts = version.conflicts if version.get("conflicts") is Dictionary else {}
	return info


## The newest version the chosen game can run (ModRequirements.game_api), {} if none.
static func best(entry: Dictionary) -> Dictionary:
	for version: Dictionary in entry.versions:
		if ModRequirements.api_problem(info_of(entry, version)).is_empty():
			return version
	return {}


## "waiting" (downloaded, for the game to close), "installed", "update" (a newer version the game can run),
## "available" or "incompatible".
static func state(entry: Dictionary) -> String:
	if entry.id in waiting():
		return "waiting"
	var installed := Mods.find(entry.id)
	var newest := best(entry)
	if installed == null:
		return "incompatible" if newest.is_empty() else "available"
	if not newest.is_empty() and VersionOrder.newer(str(newest.version), installed.version):
		return "update"
	return "installed"


## The ids of the mods whose new pack waits beside for the game to close.
static func waiting() -> Array:
	var out: Array = []
	var dir := DirAccess.open(Mods.external_dir())
	if dir:
		for file in dir.get_files():
			if file.ends_with(".pck.new"):
				out.append(file.trim_suffix(".pck.new"))
	return out


## The mod and those it needs that are not there: {"items": [[entry, version]], "error": "ERR_...|values"}, the ones
## needed first.
static func plan(mods: Array, id: String) -> Dictionary:
	var items: Array = []
	var error := _need(mods, id, "", items, {})
	return {"items": [] if error != "" else items, "error": error}


static func _need(mods: Array, id: String, wanted: String, items: Array, seen: Dictionary) -> String:
	if seen.has(id):
		return ""
	seen[id] = true
	var installed := Mods.find(id)
	if not items.is_empty() or wanted != "":
		if installed and ModRequirements.satisfies(installed.version, wanted):
			return ""
	if id == Mods.CORE_ID:
		return "ERR_MOD_NEEDS_GAME|%s" % wanted
	var entry := find(mods, id)
	if entry.is_empty():
		return "ERR_MOD_NEEDS_UNKNOWN|%s" % id
	var version := {}
	for candidate: Dictionary in entry.versions:
		if ModRequirements.satisfies(str(candidate.version), wanted) \
				and ModRequirements.api_problem(info_of(entry, candidate)).is_empty():
			version = candidate
			break
	if version.is_empty():
		return "ERR_MOD_NO_VERSION|%s" % entry.name
	var info := info_of(entry, version)
	for need: String in info.requires:
		var error := _need(mods, need, str(info.requires[need]), items, seen)
		if error != "":
			return error
	items.append([entry, version])
	return ""


## Downloads and checks every pack of a plan: nothing is installed unless all are good. Each is left as
## <id>.pck.new, and takes its place when the mods folder is read next with no game running (Mods.scan), which the
## caller does on the main thread: a game may have been started while this ran.
## Blocking. Returns "" or "ERR_...|values".
static func install(items: Array, progress: Callable = Callable(),
		cancelled: Callable = Callable()) -> String:
	var dir := Mods.external_dir()
	DirAccess.make_dir_recursive_absolute(dir)
	var http := Http.new()
	http.cancelled = cancelled
	var parts: Array = []
	var error := ""
	for item: Array in items:
		var entry: Dictionary = item[0]
		var version: Dictionary = item[1]
		if progress.is_valid():
			progress.call(entry.name)
		var part := dir.path_join(entry.id + ".pck.part")
		parts.append(part)
		error = _fetch_pack(http, entry, version, part)
		if error != "":
			break
	http.close()
	if error == "":
		for i in items.size():
			var entry: Dictionary = items[i][0]
			if DirAccess.rename_absolute(parts[i], dir.path_join(entry.id + ".pck.new")) != OK:
				error = "ERR_IN_USE"
				break
			var source := str(entry.repo)
			if source != "":
				ModLibrary.remember_source(entry.id, "%s@%s" % [source.get_slice("@", 0),
					items[i][1].get("tag", items[i][1].version)])
	for part: String in parts:
		if FileAccess.file_exists(part):
			DirAccess.remove_absolute(part)
	return error


static func _fetch_pack(http: Http, entry: Dictionary, version: Dictionary, part: String) -> String:
	var out := FileAccess.open(part, FileAccess.WRITE)
	if out == null:
		return "ERR_WRITE|" + part
	var size := int(version.get("size", 0))
	var sink := func(data: PackedByteArray) -> bool:
		return (size <= 0 or out.get_position() + data.size() <= size) and out.store_buffer(data)
	var answer := http.fetch(version.url, {"sink": sink})
	out.close()
	if answer.error != "":
		return ReleaseIndex.error_of(answer) if answer.error != "write" else "ERR_DISK_FULL"
	if Files.sha256(part) != str(version.sha256):
		return "ERR_DAMAGED|%s" % entry.name
	var reader := PckReader.open(part)
	var info := reader.mod_info(entry.id) if reader else null
	if info == null or info.version != str(version.version):
		return "ERR_MOD_BAD_PACK|%s" % entry.name
	if not ModRequirements.api_problem(info).is_empty():
		return "ERR_MOD_NO_VERSION|%s" % entry.name
	return ""


static func remove(id: String) -> String:
	var info := Mods.find(id)
	if info == null or info.builtin or info.pack_path == "":
		return "ERR_IN_USE"
	for path: String in [info.pack_path, info.pack_path + ".new"]:
		if FileAccess.file_exists(path) and DirAccess.remove_absolute(path) != OK:
			return "ERR_IN_USE"
	return ""


## The mods that would be left without something they need if `id` went.
static func needed_by(id: String) -> Array:
	return Mods.discovered.filter(func(m: ModInfo) -> bool: return m.enabled and m.requires.has(id)) \
		.map(func(m: ModInfo) -> String: return m.name)


## The picture of a catalogue entry, kept in the cache; null if there is none. Blocking.
static func picture(entry: Dictionary) -> Image:
	var url := str(entry.picture)
	if url == "":
		return null
	var path := ClientConfig.cache_dir().path_join("pictures").path_join(url.md5_text() + "." + url.get_extension())
	if not FileAccess.file_exists(path):
		var http := Http.new()
		var answer := http.fetch(url)
		http.close()
		if answer.error != "" or answer.body.size() > PICTURE_MOST:
			return null
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f:
			f.store_buffer(answer.body)
	return load_image(path)


static func load_image(path: String) -> Image:
	var data := FileAccess.get_file_as_bytes(path)
	if data.is_empty():
		return null
	var image := Image.new()
	var err := ERR_FILE_UNRECOGNIZED
	match path.get_extension().to_lower():
		"png": err = image.load_png_from_buffer(data)
		"jpg", "jpeg": err = image.load_jpg_from_buffer(data)
		"webp": err = image.load_webp_from_buffer(data)
	return image if err == OK and not image.is_empty() else null
