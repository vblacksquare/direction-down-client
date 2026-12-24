class_name ModLibrary
## What the mods menu knows beside the list itself: where an installed mod came from, its description and picture,
## what it needs, what it replaces, and profiles (named sets of mods with their order). Kept in mods.cfg.

const PROFILE_HEADER := "direction-down mod profile"
## A picture file larger than this is not shown.
const MAX_PICTURE := 4 * 1024 * 1024


static func _config() -> ConfigFile:
	var cfg := ConfigFile.new()
	cfg.load(Mods.config_path())
	return cfg


static func _save(cfg: ConfigFile) -> void:
	var err := cfg.save(Mods.config_path())
	if err != OK:
		push_error("[mods] cannot save %s: %s" % [Mods.config_path(), error_string(err)])


## "owner/repo@tag" a mod was downloaded from, else the "repo" its mod.json names, else "".
static func source_of(info: ModInfo) -> String:
	return str(_config().get_value("sources", info.id, info.repo))


static func remember_source(id: String, repo: String) -> void:
	var cfg := _config()
	cfg.set_value("sources", id, repo)
	_save(cfg)


## mod.json "description": a text, or {"ru": "...", "en": "..."} by language.
static func description(info: ModInfo) -> String:
	var text: Variant = info.description
	if text is Dictionary:
		var locale := TranslationServer.get_locale().get_slice("_", 0)
		return str(text.get(locale, text.get(Mods.MAIN_LANGUAGE, text.values()[0] if not text.is_empty() else "")))
	return str(text)


## mod.json "picture" (a .png, .jpg, .webp or .svg in the mod), also of a mod that is not loaded; null if none.
static func picture(info: ModInfo) -> Texture2D:
	if info.picture == "" or info.picture.get_extension().to_lower() not in ["png", "jpg", "jpeg", "webp", "svg"]:
		return null
	var pack: PckReader = Mods.packs.get(info.id)
	if pack == null:
		return ModFiles.texture(info.dir.path_join(info.picture)) if ModFiles.exists(info.dir.path_join(info.picture)) \
			else null
	var data := pack.read_bytes(info.dir.path_join(info.picture).simplify_path(), MAX_PICTURE)
	if data.is_empty():
		return null
	var image := Image.new()
	var err := OK
	match info.picture.get_extension().to_lower():
		"png": err = image.load_png_from_buffer(data)
		"jpg", "jpeg": err = image.load_jpg_from_buffer(data)
		"webp": err = image.load_webp_from_buffer(data)
		"svg": err = image.load_svg_from_buffer(data)
	return ImageTexture.create_from_image(image) if err == OK and not image.is_empty() else null


## What the mod says of other mods: [{"id", "least" (the versions), "have", "state"}], those it requires first; for one
## it works with or cannot run beside, also "key", the menu's line for it.
static func dependencies(info: ModInfo) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for group: Array in [["MODS_NEED_", info.requires], ["MODS_OPTIONAL_", info.optional]]:
		for id: String in group[1]:
			var wanted := str(group[1][id])
			var found := Mods.find(id)
			var state := "ok"
			if found == null:
				state = "missing"
			elif not ModRequirements.satisfies(found.version, wanted):
				state = "old"
			elif not found.enabled:
				state = "off"
			var entry := {"id": id, "least": wanted, "have": found.version if found else "", "state": state}
			if group[0] != "MODS_NEED_":
				entry["key"] = group[0] + state.to_upper()
			out.append(entry)
	for id: String in info.conflicts:
		var wanted := str(info.conflicts[id])
		var found := Mods.find(id)
		var on := found != null and found.enabled and ModRequirements.satisfies(found.version, wanted)
		out.append({"key": "MODS_CONFLICTS_ON" if on else "MODS_CONFLICTS_OK", "id": id, "least": wanted,
			"have": found.version if found else "", "state": "conflict" if on else "ok"})
	return out


## The files of the game its pack replaces, res:// paths.
static func replaced_files(info: ModInfo) -> Array:
	var pack: PckReader = Mods.packs.get(info.id)
	return [] if pack == null else pack.content_paths().filter(func(path: String) -> bool:
		return not path.begins_with(ModSet.BUILTIN_ROOT + "/%s/" % info.id))


## The definitions of other mods the loaded mod `id` took over: [{"kind", "id", "name", "from"}].
static func replaced_definitions(id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for replaced: Array in Content.replaced:
		if replaced[3] != id:
			continue
		out.append({"kind": replaced[0], "id": replaced[1], "name": _name_of(replaced[0], replaced[1]),
			"from": replaced[2]})
	return out


## What the loaded mod `id` changed or removed in others' definitions (ContentPatches):
## [{"kind", "id", "name", "from", "fields" ("" when removed)}].
static func changed_definitions(id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for change: Array in ContentPatches.changes:
		if change[3] != id or change[2] == id:
			continue
		out.append({"kind": change[0], "id": change[1], "name": _name_of(change[0], change[1]), "from": change[2],
			"fields": change[4]})
	return out


static func _name_of(kind: String, id: String) -> String:
	var key := "%s_%s_NAME" % [kind.to_upper().replace(" ", "_"), id.to_upper()]
	var text := String(TranslationServer.translate(key))
	return id if text == key else text.get_slice("|", 0)


# --- Profiles ----------------------------------------------------------------

## Name -> {"order": [ids], "off": [ids]}, in the order saved.
static func profiles() -> Dictionary:
	var out: Dictionary = {}
	var cfg := _config()
	if cfg.has_section("profiles"):
		for name in cfg.get_section_keys("profiles"):
			var value: Variant = cfg.get_value("profiles", name)
			if value is Dictionary:
				out[name] = value
	return out


static func clean_name(name: String) -> String:
	return name.strip_edges().replace("\n", " ").replace("=", "-").left(40)


## Keeps the list as it stands (order, what is on) under `name`.
static func save_profile(name: String) -> void:
	if clean_name(name) == "":
		return
	var cfg := _config()
	cfg.set_value("profiles", clean_name(name), {
		"order": Mods.discovered.map(func(m: ModInfo) -> String: return m.id),
		"off": Mods.discovered.filter(func(m: ModInfo) -> bool: return not m.enabled)
			.map(func(m: ModInfo) -> String: return m.id)})
	_save(cfg)


static func delete_profile(name: String) -> void:
	var cfg := _config()
	if cfg.has_section_key("profiles", name):
		cfg.erase_section_key("profiles", name)
		_save(cfg)


## Orders and switches the list as the profile says; a mod it does not name is switched off. Returns the ids it names
## that are not installed.
static func apply_profile(name: String) -> Array:
	var profile: Dictionary = profiles().get(name, {})
	if profile.is_empty():
		return []
	var by_id: Dictionary = {}
	for info: ModInfo in Mods.discovered:
		by_id[info.id] = info
	var order: Array = profile.get("order", [])
	var missing: Array = order.filter(func(id: String) -> bool: return not by_id.has(id))
	var sorted: Array = order.filter(func(id: String) -> bool: return by_id.has(id))
	if by_id.has(Mods.CORE_ID):
		sorted.erase(Mods.CORE_ID)
		sorted.push_front(Mods.CORE_ID)
	for info: ModInfo in Mods.discovered:
		if info.id not in sorted:
			sorted.append(info.id)
	var off: Array = profile.get("off", [])
	for id: String in by_id:
		(by_id[id] as ModInfo).enabled = id == Mods.CORE_ID or (id in order and id not in off)
	Mods.discovered.assign(sorted.map(func(id: String) -> ModInfo: return by_id[id]))
	Mods.sort_requirements()
	Mods.save_config()
	return missing


## The profile as text to send to somebody: a header, the name, then "+ id version [owner/repo@tag]" per mod, "-" for
## one that is off, in order.
static func export_profile(name: String) -> String:
	var profile: Dictionary = profiles().get(name, {})
	if profile.is_empty():
		return ""
	var lines := PackedStringArray([PROFILE_HEADER, "name: " + name])
	for id: String in profile.get("order", []):
		var info := Mods.find(id)
		var line := "%s %s" % ["-" if id in profile.get("off", []) else "+", id]
		if info:
			line += " " + info.version
			var source := source_of(info)
			if source != "":
				line += " " + source
		lines.append(line)
	return "\n".join(lines)


## Saves a profile from such a text, without applying it. {"name", "missing": [[id, source or ""]]}, or {} if the text
## is no profile.
static func import_profile(text: String) -> Dictionary:
	var lines := text.strip_edges().split("\n")
	if lines.is_empty() or lines[0].strip_edges() != PROFILE_HEADER:
		return {}
	var name := ""
	var order: Array = []
	var off: Array = []
	var missing: Array = []
	var id_pattern := RegEx.create_from_string(Modpack.ID_PATTERN)
	for i in range(1, lines.size()):
		var line := lines[i].strip_edges()
		if line.begins_with("name:"):
			name = clean_name(line.trim_prefix("name:"))
			continue
		var parts := line.split(" ", false)
		if parts.size() < 2 or parts[0] not in ["+", "-"] or not id_pattern.search(parts[1]) or parts[1] in order:
			continue
		order.append(parts[1])
		if parts[0] == "-":
			off.append(parts[1])
		if Mods.find(parts[1]) == null:
			missing.append([parts[1], parts[3] if parts.size() > 3 else ""])
	if name == "" or order.is_empty():
		return {}
	var cfg := _config()
	cfg.set_value("profiles", name, {"order": order, "off": off})
	_save(cfg)
	return {"name": name, "missing": missing}
