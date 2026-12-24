class_name ModInfo
extends RefCounted
## Parsed mod.json of one mod.

const SIDES := ["server", "client", "both"]
## What mod.json may hold.
const KEYS := ["id", "name", "version", "author", "side", "entry", "languages", "api", "requires", "load_after",
	"optional", "conflicts", "save_from", "description", "picture", "tags", "repo", "patches"]

var id := ""
var name := ""
var version := "0.0.0"
var author := ""
## "server": only the server loads it; "client": only clients (graphics, UI), never checked by servers;
## "both": gameplay content, must match exactly between server and clients.
var side := "both"
var entry := "main.gd"
var languages: Array = []
## Version of the mod API it was written for (ModApi.VERSION), "" if it does not say.
var api := ""
## Mods it cannot run without: id -> least version (ModRequirements).
var requires: Dictionary = {}
## Ids of mods it has to come after, if they are there.
var load_after: Array = []
## Mods it works with if they are there, loaded before it: id -> the versions it takes (ModRequirements.satisfies).
var optional: Dictionary = {}
## Mods it cannot run beside: id -> versions of them, "" for any.
var conflicts: Dictionary = {}
## The oldest of its own versions whose saved runs this one still goes on with, "" for its own only.
var save_from := ""
## res:// folder of the mod, always res://mods/<id>.
var dir := ""
var builtin := false
## Path of the .pck it came from, empty for built-in mods.
var pack_path := ""
var enabled := true
## The source folder it is run from (--mod-dev), "" for a built-in or packed one.
var source := ""
## For the mods menu: what it is, a text or {language: text}; a picture in the mod's folder; "owner/repo" on GitHub,
## where its releases are.
var description: Variant = ""
var picture := ""
var repo := ""
## What it is found by (ModTags), the well formed ones of mod.json "tags".
var tags: Array = []
## Method patches: script of the game -> patch script of the mod (ModPatches).
var patches: Dictionary = {}
## Keys of mod.json the game does not know.
var unknown: Array = []
## Why it was not started although it is switched on: [translation key, values...] (ModRequirements), or [].
var refused: Array = []


static func from_file(path: String) -> ModInfo:
	return from_json(FileAccess.get_file_as_string(path), path)


## path is the mod.json location inside res://.
static func from_json(text: String, path: String) -> ModInfo:
	var data: Variant = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		push_error("[mods] invalid mod.json: %s" % path)
		return null
	var m := ModInfo.new()
	m.dir = path.get_base_dir()
	m.id = str(data.get("id", m.dir.get_file()))
	m.name = str(data.get("name", m.id))
	m.version = str(data.get("version", "0.0.0"))
	m.author = str(data.get("author", ""))
	m.side = str(data.get("side", "both"))
	if m.side not in SIDES:
		push_error("[mods] %s: unknown side '%s', using 'both'" % [m.id, m.side])
		m.side = "both"
	m.entry = str(data.get("entry", "main.gd"))
	m.languages = data.get("languages", [])
	m.api = str(data.get("api", ""))
	m.description = data.get("description", "")
	m.picture = str(data.get("picture", ""))
	m.repo = str(data.get("repo", ""))
	m.tags = ModTags.clean(data.get("tags", []))
	if typeof(data.get("patches", {})) == TYPE_DICTIONARY:
		m.patches = data.get("patches", {})
	else:
		push_error("[mods] %s: \"patches\" must be {\"res://script.gd\": \"patch.gd\"}" % m.id)
	m.unknown = data.keys().filter(func(k: Variant) -> bool: return str(k) not in KEYS)
	if typeof(data.get("requires", {})) == TYPE_DICTIONARY:
		m.requires = data.get("requires", {})
	else:
		push_error("[mods] %s: \"requires\" must be {\"mod id\": \"least version\"}" % m.id)
	m.optional = _ids_with_ranges(data, "optional", m.id)
	m.conflicts = _ids_with_ranges(data, "conflicts", m.id)
	m.save_from = str(data.get("save_from", ""))
	if typeof(data.get("load_after", [])) == TYPE_ARRAY:
		m.load_after = data.get("load_after", [])
	else:
		push_error("[mods] %s: \"load_after\" must be a list of mod ids" % m.id)
	if m.id != m.dir.get_file():
		push_error("[mods] %s: id must match its folder name '%s'" % [m.id, m.dir.get_file()])
		return null
	return m


## `data[key]`: {"mod id": "versions"}, or a list of ids for any version.
static func _ids_with_ranges(data: Dictionary, key: String, mod_id: String) -> Dictionary:
	var value: Variant = data.get(key, {})
	var out := {}
	if value is Array:
		for id: Variant in value:
			out[str(id)] = ""
	elif value is Dictionary:
		for id: Variant in value:
			out[str(id)] = str(value[id])
	else:
		push_error("[mods] %s: \"%s\" must be {\"mod id\": \"versions\"} or a list of mod ids" % [mod_id, key])
	return out


func signature() -> String:
	return "%s@%s" % [id, version]
