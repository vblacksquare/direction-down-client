class_name ModSet
extends RefCounted
## The mods found on this computer and which of them run in this process: read from disk, ordered and checked, but not
## mounted or started. Boot asks before the game's own scripts are loaded, so nothing here or in what it uses (ModInfo,
## ModRequirements, PckReader) may name another class of the game: that would load it, and a mod could no longer
## replace it.

const BUILTIN_ROOT := "res://mods"
const ORDER_FILE := "user://mods.cfg"
## Always loaded first: the base game is a mod like any other, but everything depends on it.
const CORE_ID := "core"
## Switch (--broken-mods=id,id): mods Boot found to replace scripts with ones that don't compile.
const BROKEN_ARG := "broken-mods"

## The process's arguments (Net.args) and its side, "server" or "client".
var args: Dictionary
var side := ""
## Every mod found, in load order; ModInfo.refused says why one that is switched on does not run.
var discovered: Array[ModInfo] = []
## .pck file table of each external mod, by id.
var packs: Dictionary = {}
## Those that are to run, refused ones included, and those that do, both in load order.
var wanted: Array[ModInfo] = []
## Folders and packs that are no mod, one line each, starting with the id they would have.
var bad: Array[String] = []
var running: Array[ModInfo] = []


static func find(p_args: Dictionary, p_side: String) -> ModSet:
	var out := ModSet.new()
	out.args = p_args
	out.side = p_side
	out._find()
	return out


## A folder typed on the command line: a relative one is from where the game was started (on Windows, where that is not
## known, from the game's folder), and when it runs from source also from the project.
static func absolute(path: String) -> String:
	if not path.is_absolute_path():
		var from := OS.get_environment("PWD")
		if OS.has_feature("editor"):
			if from == "" or not DirAccess.dir_exists_absolute(from.path_join(path)):
				from = ProjectSettings.globalize_path("res://")
		elif from == "":
			from = OS.get_executable_path().get_base_dir()
		path = from.path_join(path)
	return path.simplify_path().trim_suffix("/")


## Folder with external .pck mods.
static func external_dir(p_args: Dictionary) -> String:
	if p_args.has("mods-dir"):
		return p_args["mods-dir"]
	if OS.has_feature("editor"):
		return ProjectSettings.globalize_path("res://build/mods")
	return OS.get_executable_path().get_base_dir().path_join("mods")


static func config_path(p_args: Dictionary) -> String:
	return p_args.get("mods-cfg", ORDER_FILE)


## Mounts a mod's pack over res://. Built-in mods have none.
static func mount(info: ModInfo) -> bool:
	if info.pack_path == "" or ProjectSettings.load_resource_pack(info.pack_path, true):
		return true
	push_error("[mods] failed to mount %s" % info.pack_path)
	return false


## Why `mods`, meant to run together, cannot: mod id -> reason (ModRequirements.problems).
static func refusals(mods: Array, by_id: Dictionary, p_args: Dictionary) -> Dictionary:
	var broken: PackedStringArray = str(p_args.get(BROKEN_ARG, "")).split(",", false)
	var out: Dictionary = {}
	for info: ModInfo in mods:
		if info.id in broken:
			out[info.id] = ["MODS_BROKEN_SCRIPTS"]
	out.merge(ModRequirements.problems(mods.filter(func(m: ModInfo) -> bool: return not out.has(m.id)), by_id))
	return out


## The game's scripts a mod's pack replaces, res:// paths.
func replaced_scripts(info: ModInfo) -> Array:
	var pack: PckReader = packs.get(info.id)
	return [] if pack == null else pack.content_paths().filter(func(path: String) -> bool:
		return path.get_extension() == "gd" and not path.begins_with(BUILTIN_ROOT + "/"))


func _find() -> void:
	var by_id: Dictionary = {}
	for info in _discover_builtin():
		by_id[info.id] = info
	for info in _discover_dev() + _discover_packs():
		if by_id.has(info.id) and (by_id[info.id] as ModInfo).source != "":
			continue  # run from its source folder instead
		if by_id.has(info.id):
			push_error("[mods] %s: a built-in mod cannot be replaced by a pack" % info.id)
			continue
		by_id[info.id] = info
	_order(by_id)
	wanted = discovered.filter(_should_run)
	var refused := refusals(wanted, by_id, args)
	for info: ModInfo in wanted:
		info.refused = refused.get(info.id, [])
	running = wanted.filter(func(m: ModInfo) -> bool: return m.refused.is_empty())


func _should_run(info: ModInfo) -> bool:
	if args.has(ModStart.SKIP_ARG) and info.id != CORE_ID:
		return false
	if info.side != "both" and info.side != side:
		return false
	if info.side == "both" and info.id != CORE_ID and args.has("mod-set"):
		return info.id in str(args["mod-set"]).split(",", false)
	return info.enabled


func _discover_builtin() -> Array[ModInfo]:
	var out: Array[ModInfo] = []
	var d := DirAccess.open(BUILTIN_ROOT)
	if d == null:
		push_error("[mods] no %s folder" % BUILTIN_ROOT)
		return out
	for sub in d.get_directories():
		var path := BUILTIN_ROOT.path_join(sub).path_join("mod.json")
		if FileAccess.file_exists(path):
			var info := ModInfo.from_file(path)
			if info:
				info.builtin = true
				out.append(info)
	return out


## Reads <id>.pck files without mounting them. A pack must contain res://mods/<id>/mod.json.
func _discover_packs() -> Array[ModInfo]:
	var out: Array[ModInfo] = []
	var dir := external_dir(args)
	var d := DirAccess.open(dir)
	if d == null:
		return out
	_swap_updates(dir)
	var files := d.get_files()
	files.sort()
	for f in files:
		if f.get_extension() != "pck":
			continue
		var pack_path := dir.path_join(f)
		var id := f.get_basename()
		var reader := PckReader.open(pack_path)
		if reader == null:
			push_error("[mods] cannot read %s" % pack_path)
			continue
		var info := reader.mod_info(id)
		if info == null:
			bad.append("%s: not started: %s is not a mod's pack: it has no readable res://mods/%s/mod.json" % [id, f, id])
			push_error("[mods] %s has no valid res://mods/%s/mod.json (pack file name must be <mod id>.pck)" % [f, id])
			continue
		info.pack_path = pack_path
		packs[info.id] = reader
		out.append(info)
	return out


## The source folders of --mod-dev=folder,folder, packed: they stand for the same mod of the mods folder.
func _discover_dev() -> Array[ModInfo]:
	var out: Array[ModInfo] = []
	for part: String in str(args.get("mod-dev", "")).split(",", false):
		var folder := absolute(part)
		var broken := _bad_json(folder.path_join("mod.json"))
		if broken != "":
			bad.append("%s: not started: %s" % [folder.get_file(), broken])
		var pack_path := ModPacker.pack(folder)
		if pack_path == "":
			continue
		var reader := PckReader.open(pack_path)
		var id := str(JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("mod.json"))).id)
		var info := reader.mod_info(id) if reader else null
		if info == null:
			push_error("[mods] --mod-dev: %s does not make a mod" % folder)
			continue
		info.pack_path = pack_path
		info.source = folder
		packs[info.id] = reader
		out.append(info)
	return out


## Why the mod.json at `path` cannot be read, "" if it can.
static func _bad_json(path: String) -> String:
	if not FileAccess.file_exists(path):
		return "there is no %s" % path
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) == OK:
		return ""
	return "mod.json is not valid JSON, line %d: %s" % [json.get_error_line() + 1, json.get_error_message()]


## An update of a mod that was loaded waits beside its pack as <id>.pck.new (ModDownloader) and takes its place
## here, before anything is mounted. Not in a server the client started: that client still reads the old one.
func _swap_updates(dir: String) -> void:
	if args.has("local"):
		return
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".pck.new"):
			var err := DirAccess.rename_absolute(dir.path_join(f), dir.path_join(f.trim_suffix(".new")))
			if err != OK:
				push_error("[mods] cannot put %s in place: %s" % [f, error_string(err)])


## core first, then the user's saved order, then the rest alphabetically; a mod always after those it requires.
func _order(by_id: Dictionary) -> void:
	var cfg := ConfigFile.new()
	cfg.load(config_path(args))
	var saved_order: Array = cfg.get_value("mods", "order", [])
	var disabled: Array = cfg.get_value("mods", "disabled", [])
	var ids: Array = by_id.keys()
	ids.sort()
	var order: Array = []
	if by_id.has(CORE_ID):
		order.append(CORE_ID)
	for id in saved_order:
		if by_id.has(id) and id not in order:
			order.append(id)
	for id in ids:
		if id not in order:
			order.append(id)
	for id: String in ModRequirements.ordered(order, by_id):
		var info: ModInfo = by_id[id]
		info.enabled = id == CORE_ID or info.source != "" or id not in disabled
		discovered.append(info)
