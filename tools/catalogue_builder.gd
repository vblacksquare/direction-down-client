class_name CatalogueBuilder
extends RefCounted
## Makes or grows the mod catalogue (mods.json and the packs beside it) from a folder of <id>.pck files. Each pack is
## added as a version of its mod; versions the catalogue already has are kept, so that older games still find one
## they can run.
##
## godot --headless --path . --script res://tools/make_catalogue.gd -- --packs=DIR --out=DIR [--meta=FILE]
##     [--date=YYYY-MM-DD]
##
## DIR of --out is the index release's. `meta` is JSON by mod id: {"repo", "tags": [], "description": text or
## {language: text}, "picture": a .jpg/.png/.webp beside the meta file}; what it does not say comes from mod.json.


## "" or what went wrong.
static func build(args: Dictionary) -> String:
	var packs := str(args.get("packs", ""))
	var out := str(args.get("out", ""))
	if packs == "" or out == "":
		return "--packs and --out are required"
	var meta_path := str(args.get("meta", ""))
	var meta := JsonFile.read(meta_path) if meta_path != "" else {}
	if meta_path != "" and meta.is_empty():
		return "cannot read " + meta_path
	var dir := DirAccess.open(packs)
	if dir == null:
		return "no folder " + packs
	DirAccess.make_dir_recursive_absolute(out)
	var path := out.path_join("mods.json")
	var catalogue := JsonFile.read(path)
	if catalogue.is_empty():
		catalogue = {"format": 1, "mods": []}
	var mods: Dictionary = {}
	for entry: Variant in catalogue.get("mods", []):
		if entry is Dictionary:
			mods[entry.get("id")] = entry
	var files := Array(dir.get_files())
	files.sort()
	for file: String in files:
		if file.get_extension() != "pck":
			continue
		var id := file.get_basename()
		var pack := packs.path_join(file)
		var reader := PckReader.open(pack)
		var info := reader.mod_info(id) if reader else null
		if info == null:
			return "%s is not a mod pack" % file
		var extra: Dictionary = meta.get(id, {})
		var entry: Dictionary = mods.get(id, {"id": id, "versions": []})
		entry.merge({"name": info.name, "author": info.author, "side": info.side,
			"repo": str(extra.get("repo", info.repo)), "tags": extra.get("tags", []),
			"description": extra.get("description", info.description)}, true)
		var picture := str(extra.get("picture", ""))
		if picture != "":
			var from := meta_path.get_base_dir().path_join(picture)
			var name := "%s.%s" % [id, picture.get_extension()]
			if DirAccess.copy_absolute(from, out.path_join(name)) != OK:
				return "cannot copy the picture " + from
			entry["picture"] = name
		var asset := "%s-%s.pck" % [id, info.version]
		if DirAccess.copy_absolute(pack, out.path_join(asset)) != OK:
			return "cannot write " + asset
		var version := {"version": info.version, "api": info.api, "requires": info.requires,
			"conflicts": info.conflicts, "url": asset, "size": Files.length(pack), "sha256": Files.sha256(pack),
			"date": str(args.get("date", Time.get_date_string_from_system(true)))}
		entry["versions"] = (entry.versions as Array).filter(func(v: Variant) -> bool:
			return v is Dictionary and v.get("version") != info.version)
		entry.versions.append(version)
		mods[id] = entry
	var list := mods.values()
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a.name).naturalnocasecmp_to(str(b.name)) < 0)
	catalogue["mods"] = list
	catalogue["generated"] = Time.get_datetime_string_from_system(true) + "Z"
	if JsonFile.write(path, catalogue) != OK:
		return "cannot write mods.json"
	print("make_catalogue: %d mods -> %s" % [list.size(), path])
	return ""
