extends Node
## The mods installed in the client's shared folder, under the name the shared mod code knows (the game's Mods).
## The client never runs a mod: it reads each pack's file table and mod.json (PckReader), and keeps the order, what is
## on and the profiles in the same mods.cfg the game it starts reads (--mods-dir, --mods-cfg).

const CORE_ID := ModSet.CORE_ID
const MAIN_LANGUAGE := "ru"

var discovered: Array[ModInfo] = []
## .pck file table of each external mod, by id.
var packs: Dictionary = {}
## Where the packs and mods.cfg are; set by the client before the first scan (ClientPaths).
var dir := ""
var cfg_path := ""
## Says whether a game the client watches runs: its packs are not touched then (set by App).
var game_runs := Callable()


func external_dir() -> String:
	return dir


func config_path() -> String:
	return cfg_path


## Reads the folder again.
func scan() -> void:
	var args := {"mods-dir": dir, "mods-cfg": cfg_path}
	# ModSet puts the packs that wait (<id>.pck.new) in place as it reads, unless told it is a server a client
	# started ("local"): the same holds under a running game.
	if is_loaded(""):
		args["local"] = "true"
	var found := ModSet.find(args, "client")
	discovered = found.discovered
	packs = found.packs


func find(id: String) -> ModInfo:
	for info in discovered:
		if info.id == id:
			return info
	return null


## A pack put into the folder a moment ago.
func add_installed(info: ModInfo, pack: PckReader) -> void:
	for i in discovered.size():
		if discovered[i].id == info.id:
			info.enabled = discovered[i].enabled
			discovered[i] = info
			packs[info.id] = pack
			return
	discovered.append(info)
	packs[info.id] = pack
	sort_requirements()


## The client loads no mod, the game it has started may have any: while it runs, a new pack waits.
func is_loaded(_id: String) -> bool:
	return game_runs.is_valid() and game_runs.call()


func sort_requirements() -> void:
	var by_id := by_ids()
	discovered.assign(ModRequirements.ordered(by_id.keys(), by_id).map(func(id: String) -> ModInfo: return by_id[id]))


func by_ids() -> Dictionary:
	var out: Dictionary = {}
	for info in discovered:
		out[info.id] = info
	return out


func save_config() -> void:
	var cfg := ConfigFile.new()
	cfg.load(cfg_path)
	cfg.set_value("mods", "order", discovered.map(func(m: ModInfo) -> String: return m.id))
	cfg.set_value("mods", "disabled", discovered.filter(func(m: ModInfo) -> bool: return not m.enabled)
		.map(func(m: ModInfo) -> String: return m.id))
	DirAccess.make_dir_recursive_absolute(cfg_path.get_base_dir())
	var err := cfg.save(cfg_path)
	if err != OK:
		push_error("[mods] cannot save %s: %s" % [cfg_path, error_string(err)])


## Why the mods switched on could not all start in the game the client is about to start (ModRequirements.game_api).
func requirement_problems() -> Dictionary:
	return ModSet.refusals(discovered.filter(func(m: ModInfo) -> bool: return m.enabled), by_ids(), {})
