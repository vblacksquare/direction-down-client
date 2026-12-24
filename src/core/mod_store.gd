class_name ModStore
## The mod catalogue (mods.json of the index release) and what the client does with it: judge each mod against the
## version of the game that is chosen, install it with what it needs, update and remove it. The rules of what runs
## with what are the game's own (ModRequirements), and so is the list of what is installed (Mods).

const CACHE := "mods.json"
const PICTURE_MOST := 4 * 1024 * 1024
## The most pixels of a side of a picture that is unpacked: a small file can hold a huge one.
const PICTURE_SIDE := 4096
## Names, descriptions and notes are strangers' words: these lengths are the most of them that are kept.
const NAME_MOST := 60
const AUTHOR_MOST := 40
const TEXT_MOST := 600
const FOUND_TAGS_MOST := 48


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


## Only what is well formed, with whole addresses, versions newest first. The crawler cleans strangers' words before
## they get into the list; they are cleaned here again, for a list from anywhere. The keys it added (repo, official,
## stars, downloads, dates, contents, auto_tags, featured, notes) may be missing: then they are empty.
static func clean(list: Array, base: String) -> Array:
	var out: Array = []
	var id_pattern := RegEx.create_from_string(Modpack.ID_PATTERN)
	var repo_pattern := RegEx.create_from_string("^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$")
	var own := ClientConfig.repo.get_slice("/", 0).to_lower()
	for raw: Variant in list:
		if not raw is Dictionary or id_pattern.search(str(raw.get("id", ""))) == null or str(raw.id) == Mods.CORE_ID:
			continue
		var versions: Array = []
		for v: Variant in raw.get("versions", []):
			if v is Dictionary and str(v.get("version", "")) != "" and str(v.get("url", "")) != "" \
					and str(v.get("sha256", "")).length() == 64:
				var version: Dictionary = v.duplicate()
				version.url = ClientConfig.resolve(str(v.url), base)
				version.notes = plain_block(v.get("notes", ""), TEXT_MOST)
				version.date = _date(v.get("date", ""))
				versions.append(version)
		if versions.is_empty():
			continue
		versions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return VersionOrder.newer(str(a.version), str(b.version)))
		var entry: Dictionary = raw.duplicate()
		entry.versions = versions
		for key: String in ["name", "author", "repo", "side", "picture"]:
			entry[key] = str(entry.get(key, ""))
		entry.name = plain_line(entry.name, NAME_MOST)
		entry.author = plain_line(entry.author, AUTHOR_MOST)
		if entry.name == "":
			entry.name = entry.id
		if entry.picture != "":
			entry.picture = ClientConfig.resolve(entry.picture, base)
		if repo_pattern.search(entry.repo.get_slice("@", 0)) == null:
			entry.repo = ""
		var description: Variant = entry.get("description", "")
		if description is Dictionary:
			var texts := {}
			for language: Variant in description:
				texts[str(language)] = plain_block(description[language], TEXT_MOST)
			entry.description = texts
		else:
			entry.description = plain_block(description, TEXT_MOST)
		entry.tags = ModTags.clean(entry.get("tags"))
		entry.auto_tags = _found_tags(entry.get("auto_tags"), entry.tags)
		entry.contents = _contents(entry.get("contents"))
		for key: String in ["stars", "downloads"]:
			var number: Variant = entry.get(key, 0)
			entry[key] = maxi(int(number), 0) if number is float or number is int else 0
		entry.created = _date(entry.get("created", ""))
		entry.updated = _date(entry.get("updated", ""))
		if entry.updated == "":
			entry.updated = versions[0].date
		var official: Variant = entry.get("official")
		entry.official = official if official is bool \
			else own != "" and entry.repo.get_slice("/", 0).to_lower() == own
		entry.featured = entry.get("featured") is bool and entry.featured
		out.append(entry)
	return out


## One line of at most `most` characters, without what has no place in a name: control characters, the ones that
## turn the direction of text or hide, and marks piled on one letter.
static func plain_line(value: Variant, most: int) -> String:
	return " ".join(plain_block(value, most).split("\n", false))


## Like plain_line, but lines stay lines.
static func plain_block(value: Variant, most: int) -> String:
	if not value is String:
		return ""
	var text := (value as String).left(most * 4).replace("\r", "").replace("\t", " ")
	text = _hidden().sub(text, "", true)
	text = _marks().sub(text, "$1", true).strip_edges()
	return text if text.length() <= most else text.left(most - 1).strip_edges() + "…"


static var _hidden_pattern: RegEx
static var _marks_pattern: RegEx


static func _hidden() -> RegEx:
	if _hidden_pattern == null:
		_hidden_pattern = RegEx.create_from_string("(?!\\n)[\\p{Cc}\\p{Cf}\\p{Co}\\x{2028}\\x{2029}]")
	return _hidden_pattern


static func _marks() -> RegEx:
	if _marks_pattern == null:
		_marks_pattern = RegEx.create_from_string("(\\p{M}{2})\\p{M}+")
	return _marks_pattern


static func _date(value: Variant) -> String:
	var text := str(value).left(10)
	return text if text.length() == 10 and text[4] == "-" and text[7] == "-" \
		and text.replace("-", "").is_valid_int() else ""


static func _found_tags(value: Variant, named: Array) -> Array:
	var out: Array = []
	if value is Array:
		for tag: Variant in value:
			if tag is String and ModTags.well_formed(tag) and tag not in named and tag not in out \
					and out.size() < FOUND_TAGS_MOST:
				out.append(tag)
	return out


## {"adds": {kind: count}, "effects": [ids], "overrides": bool}, {} if the list does not say.
static func _contents(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return {}
	var adds := {}
	var said: Variant = value.get("adds")
	if said is Dictionary:
		for kind: Variant in said:
			var count := int(said[kind]) if said[kind] is float or said[kind] is int else 0
			if ModTags.well_formed(str(kind)) and count > 0:
				adds[str(kind)] = mini(count, 9999)
	var effects: Array = []
	if value.get("effects") is Array:
		for effect: Variant in (value.effects as Array).slice(0, 32):
			var id := plain_line(effect, 48)
			if id != "":
				effects.append(id)
	return {"adds": adds, "effects": effects, "overrides": value.get("overrides") is bool and value.overrides}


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
		var body := PackedByteArray()
		# Given up as soon as it is too large: the file may have been changed since it was listed.
		var sink := func(data: PackedByteArray) -> bool:
			if body.size() + data.size() > PICTURE_MOST:
				return false
			body.append_array(data)
			return true
		var answer := http.fetch(url, {"sink": sink})
		http.close()
		if answer.error != "":
			return null
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f:
			f.store_buffer(body)
	return load_image(path)


static func load_image(path: String) -> Image:
	var data := FileAccess.get_file_as_bytes(path)
	var size := picture_size(data)
	if size.x <= 0 or size.y <= 0 or size.x > PICTURE_SIDE or size.y > PICTURE_SIDE:
		return null
	var image := Image.new()
	var err := ERR_FILE_UNRECOGNIZED
	match path.get_extension().to_lower():
		"png": err = image.load_png_from_buffer(data)
		"jpg", "jpeg": err = image.load_jpg_from_buffer(data)
		"webp": err = image.load_webp_from_buffer(data)
	return image if err == OK and not image.is_empty() else null


## Width and height a PNG, JPEG or WebP says it has in its first bytes, (0, 0) if it is none of them.
static func picture_size(data: PackedByteArray) -> Vector2i:
	var n := data.size()
	if n >= 24 and data.decode_u32(0) == 0x474E5089:
		return Vector2i(_big(data, 16, 4), _big(data, 20, 4))
	if n >= 4 and data[0] == 0xFF and data[1] == 0xD8:
		var at := 2
		while at + 9 <= n and data[at] == 0xFF:
			var marker := data[at + 1]
			if marker == 0xFF:
				at += 1
			elif marker == 0x01 or (marker >= 0xD0 and marker <= 0xD8):
				at += 2
			elif marker >= 0xC0 and marker <= 0xCF and marker not in [0xC4, 0xC8, 0xCC]:
				return Vector2i(_big(data, at + 7, 2), _big(data, at + 5, 2))
			else:
				at += 2 + _big(data, at + 2, 2)
	if n >= 30 and data.slice(0, 4).get_string_from_ascii() == "RIFF" and data.slice(8, 12).get_string_from_ascii() == "WEBP":
		match data.slice(12, 16).get_string_from_ascii():
			"VP8 ":
				return Vector2i(data.decode_u16(26) & 0x3FFF, data.decode_u16(28) & 0x3FFF)
			"VP8L":
				var bits := data.decode_u32(21)
				return Vector2i((bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1)
			"VP8X":
				return Vector2i((data.decode_u32(24) & 0xFFFFFF) + 1, (data.decode_u32(26) >> 8) + 1)
	return Vector2i.ZERO


static func _big(data: PackedByteArray, at: int, bytes: int) -> int:
	var out := 0
	for i in bytes:
		out = out << 8 | data[at + i]
	return out
