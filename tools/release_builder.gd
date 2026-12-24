class_name ReleaseBuilder
extends RefCounted
## Turns exports of the game (or of the client) into the files of a GitHub release the client understands, and adds
## the release to the index: versions.json for the game, client.json for the client (ReleaseIndex says why two). Used by
## the release workflows of both repositories and by tools/release_local.sh.
##
## godot --headless --path . --script res://tools/make_release.gd -- --version=0.2.0 --out=DIR
##     [--windows=DIR] [--linux=DIR] [--macos=DIR|app.zip]   the exported game, one folder per platform
##     [--index=DIR]        the index release's folder: versions.json there is read and written (client.json only
##                          written)
##     [--channel=stable|test] [--date=YYYY-MM-DD] [--title=TEXT] [--notes=FILE] [--mod-api=1.20]
##     [--core-version=X] [--engine=4.8] [--client] [--tag=v0.2.0]
##
## The mod API and the version of the base game (which mods name in "requires") are read from the exported game itself.
## The client's own copies of them (shared/, mods/core) may be older or newer than the game that is released.
## DIR of --out receives manifest.json, the files under flat names, and a table of chunks for every large one.
## With --client the release is of the client itself.

## Files at least this large get a table of chunks, so that an update downloads only what changed in them.
const LARGE := 1 << 20
const PLATFORMS := ["windows", "linux", "macos"]
## Not part of the game: the exports carry the docs for mod authors beside it, and a Mac leaves its own files.
const SKIP := ["docs", "__MACOSX", ".DS_Store"]

## Where the exported game says what mods can count on.
const API_SCRIPT := "res://src/shared/mods/mod_requirements.gd"
const CORE_INFO := "res://mods/core/mod.json"

var _args: Dictionary = {}
var _mod_api := ""
var _core_version := ""


## "" or what went wrong. `args`: the options above, without the dashes.
static func build(args: Dictionary) -> String:
	var builder := ReleaseBuilder.new()
	builder._args = args
	return builder._make()


func _make() -> String:
	var version := str(_args.get("version", ""))
	var out := str(_args.get("out", ""))
	if version == "" or out == "":
		return "--version and --out are required"
	if RegEx.create_from_string("^[0-9][0-9A-Za-z._+-]{0,40}$").search(version) == null:
		return "bad version %s (1.2.3 or 1.2.3-test1, no leading v)" % version
	DirAccess.make_dir_recursive_absolute(out)
	_mod_api = str(_args.get("mod-api", ""))
	_core_version = str(_args.get("core-version", ""))
	var platforms: Dictionary = {}
	var sizes: Dictionary = {}
	for platform: String in PLATFORMS:
		var from := str(_args.get(platform, ""))
		if from == "":
			continue
		var error := _platform(platform, from, out, platforms, sizes)
		if error != "":
			return error
	if platforms.is_empty():
		return "name at least one of --windows, --linux, --macos"
	if not _args.has("client") and (_mod_api == "" or _core_version == ""):
		return "the export does not say its mod API or its base game's version: --mod-api and --core-version do"
	var manifest := {"format": 1, "version": version, "mod_api": _mod_api, "core_version": _core_version,
		"engine": str(_args.get("engine", "4.8")), "platforms": platforms}
	if not _write(out.path_join("manifest.json"), JSON.stringify(manifest, "\t")):
		return "cannot write manifest.json"
	print("make_release: %s %s -> %s (%s)" % ["client" if _args.has("client") else "game", version, out, ", ".join(platforms.keys())])
	return _add_to_index(manifest, sizes) if _args.has("index") else ""


## The files of one platform: copied into `out` under their flat names, and listed. "" or what went wrong.
func _platform(platform: String, from: String, out: String, platforms: Dictionary, sizes: Dictionary) -> String:
	var version := str(_args.version)
	var name := "direction-down-client" if _args.has("client") else "direction-down"
	if from.ends_with(".zip"):
		from = _unzip(from, out.path_join(".unzipped-" + platform))
		if from == "":
			return "cannot unpack " + str(_args[platform])
	var list := _walk(from, "")
	if list.is_empty():
		return "nothing in " + from
	var run := _program(platform, list)
	if run == "":
		return "no program of %s in %s" % [platform, from]
	var files: Array = []
	var total := 0
	for path: String in list:
		var file := from.path_join(path)
		# Flat names, one release holds the files of every system. GitHub renames other characters.
		var asset := _asset_name("%s-%s-%s--%s" % [name, version, platform, path.replace("/", "--")])
		if FileAccess.file_exists(out.path_join(asset)) and files.any(func(f: Dictionary) -> bool: return f.asset == asset):
			return "two files of %s would both be %s" % [platform, asset]
		var table := Chunks.table(file)
		if table.is_empty():
			return "cannot read " + file
		if not _args.has("client"):
			_ask(file)
		if DirAccess.copy_absolute(file, out.path_join(asset)) != OK:
			return "cannot write " + asset
		var entry := {"path": path, "asset": asset, "size": table.size, "sha256": table.sha256}
		if path == run:
			entry["exec"] = true
		if int(table.size) >= LARGE:
			entry["chunks"] = asset + ".chunks.json"
			if not _write(out.path_join(entry.chunks), JSON.stringify(table)):
				return "cannot write " + entry.chunks
		files.append(entry)
		total += int(table.size)
	platforms[platform] = {"run": run, "files": files}
	sizes[platform] = total
	Files.remove(out.path_join(".unzipped-" + platform))
	return ""


## What the game's pack, if `file` is or holds it, says of itself; the options go before it.
func _ask(file: String) -> void:
	var pack := PckReader.open(file, PckReader.embedded_start(file))
	if pack == null:
		return
	if _mod_api == "":
		var said := RegEx.create_from_string("(?m)^const API_VERSION := \"([0-9.]+)\"").search(pack.read_text(API_SCRIPT))
		_mod_api = said.get_string(1) if said else ""
	if _core_version == "":
		var info: Variant = JSON.parse_string(pack.read_text(CORE_INFO)) if pack.files.has(CORE_INFO) else null
		_core_version = str(info.get("version", "")) if info is Dictionary else ""


static func _asset_name(text: String) -> String:
	return RegEx.create_from_string("[^0-9A-Za-z._-]").sub(text, "_", true)


func _add_to_index(manifest: Dictionary, sizes: Dictionary) -> String:
	var version: String = manifest.version
	var client := _args.has("client")
	var file := "client.json" if client else "versions.json"
	var path := str(_args.index).path_join(file)
	var index := {} if client else JsonFile.read(path)
	if index.is_empty():
		index = {"format": 1}
	var tag := str(_args.get("tag", ("client-v" if client else "v") + version))
	var notes_file := str(_args.get("notes", ""))
	var entry := {"version": version, "tag": tag,
		"date": str(_args.get("date", Time.get_date_string_from_system(true))),
		"channel": str(_args.get("channel", "test" if "-" in version else "stable")),
		"title": str(_args.get("title", "")),
		"notes": FileAccess.get_file_as_string(notes_file).strip_edges() if notes_file != "" else "",
		"manifest": tag + "/manifest.json", "mod_api": manifest.mod_api, "sizes": sizes}
	if client:
		index["client"] = entry
	else:
		var others: Array = index.get("versions", []).filter(func(v: Variant) -> bool:
			return v is Dictionary and v.get("version") != version)
		others.append(entry)
		others.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return VersionOrder.newer(str(a.version), str(b.version)))
		index["versions"] = others
	index["generated"] = Time.get_datetime_string_from_system(true) + "Z"
	return "" if JsonFile.write(path, index) == OK else "cannot write " + file


## What is started: of Windows the .exe (not its console wrapper), of Linux the .x86_64, of macOS the program in the
## bundle.
static func _program(platform: String, list: Array) -> String:
	for path: String in list:
		match platform:
			"windows":
				if path.ends_with(".exe") and not path.ends_with(".console.exe"):
					return path
			"linux":
				if path.ends_with(".x86_64") or path.ends_with(".arm64"):
					return path
			"macos":
				if ".app/Contents/MacOS/" in path:
					return path
	return ""


static func _walk(root: String, under: String) -> Array:
	var out: Array = []
	var dir := DirAccess.open(root.path_join(under))
	if dir == null:
		return out
	dir.include_hidden = true
	for file in dir.get_files():
		if file not in SKIP:
			out.append(under.path_join(file) if under != "" else file)
	for sub in dir.get_directories():
		if sub not in SKIP:
			out.append_array(_walk(root, under.path_join(sub) if under != "" else sub))
	out.sort()
	return out


## Godot's macOS export is a zip; the folder it unpacks into, "" on failure.
static func _unzip(zip: String, to: String) -> String:
	var reader := ZIPReader.new()
	if reader.open(zip) != OK:
		return ""
	Files.remove(to)
	for path in reader.get_files():
		var clean := path.trim_suffix("/")
		if path.ends_with("/") or not Files.is_safe_relative(clean):
			continue
		DirAccess.make_dir_recursive_absolute(to.path_join(path).get_base_dir())
		var f := FileAccess.open(to.path_join(path), FileAccess.WRITE)
		if f == null:
			return ""
		f.store_buffer(reader.read_file(path))
	reader.close()
	return to


static func _write(path: String, text: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	return f != null and f.store_string(text)
