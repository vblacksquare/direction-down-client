class_name ModTags
extends RefCounted
## The words mods are found by: the tags of mod.json "tags" and the vocabulary beside this script (mod_tags.json),
## with a name in both languages and the other words a player may type. A tag outside it is a free one: searched as it
## is, without a name. The client carries a copy of both files, so this names no autoload and no other class.

const FILE := "mod_tags.json"
## The most tags one mod may have, and what a tag looks like: what a GitHub topic may be.
const MAX := 12
const FORM := "^[a-z0-9][a-z0-9-]{0,34}$"

static var _groups: Array = []
## Tag id -> its entry, with "group" added.
static var _by_id: Dictionary = {}
static var _form: RegEx


## The vocabulary: [{"id", "name": {language: text}, "tags": [{"id", "name", "words"}]}], not to be changed.
static func groups() -> Array:
	_load()
	return _groups


static func known(tag: String) -> bool:
	_load()
	return _by_id.has(tag)


## "kind", "mechanic" or "effect"; "" for a free tag.
static func group_of(tag: String) -> String:
	_load()
	return _by_id[tag].group if _by_id.has(tag) else ""


## The tag's name for a player, in `language` or else in English; a free tag is its own name.
static func name_of(tag: String, language: String) -> String:
	_load()
	if not _by_id.has(tag):
		return tag
	var names: Dictionary = _by_id[tag].name
	return str(names.get(language.left(2), names.get("en", tag)))


static func well_formed(tag: String) -> bool:
	if _form == null:
		_form = RegEx.create_from_string(FORM)
	var found := _form.search(tag)
	# "$" would let a newline at the end through.
	return found != null and found.get_string() == tag


## The tags of `raw` (mod.json "tags") that can be used: well formed, each once, at most MAX.
static func clean(raw: Variant) -> Array:
	var out: Array = []
	if typeof(raw) != TYPE_ARRAY and typeof(raw) != TYPE_PACKED_STRING_ARRAY:
		return out
	for value: Variant in raw:
		if typeof(value) == TYPE_STRING and well_formed(value) and not out.has(value) and out.size() < MAX:
			out.append(value)
	return out


## Every word a tag may be found by, in lower case: its id, both names and the other words.
static func words_of(tag: String) -> PackedStringArray:
	_load()
	var out := PackedStringArray([tag.to_lower()])
	if not _by_id.has(tag):
		return out
	var entry: Dictionary = _by_id[tag]
	for word: Variant in (entry.name as Dictionary).values() + (entry.get("words", []) as Array):
		if not out.has(str(word).to_lower()):
			out.append(str(word).to_lower())
	return out


## The known tag an unknown one was probably meant to be, "" if none is near.
static func nearest(tag: String) -> String:
	_load()
	var typed := tag.to_lower().replace("_", "-").strip_edges()
	if _by_id.has(typed):
		return typed
	# Another word for it, or its plural: "modes", "fire", "necro".
	for id: String in _by_id:
		var words := words_of(id)
		if words.has(typed) or words.has(typed.replace("-", " ")):
			return id
	if typed.ends_with("s") and _by_id.has(typed.trim_suffix("s")):
		return typed.trim_suffix("s")
	# A slip of the fingers: one letter in a short word, two or three in a long one.
	var best := ""
	var least := 1 + clampi(typed.length() / 4, 1, 3)
	for id: String in _by_id:
		var far := _distance(typed, id)
		if far < least:
			best = id
			least = far
	return best


## Letters to add, drop, change or swap to make `a` into `b`.
static func _distance(a: String, b: String) -> int:
	var rows: Array[PackedInt32Array] = []
	for i in a.length() + 1:
		var row := PackedInt32Array()
		row.resize(b.length() + 1)
		row[0] = i
		rows.append(row)
	for j in b.length() + 1:
		rows[0][j] = j
	for i in range(1, a.length() + 1):
		for j in range(1, b.length() + 1):
			var far := mini(mini(rows[i - 1][j] + 1, rows[i][j - 1] + 1),
				rows[i - 1][j - 1] + (0 if a[i - 1] == b[j - 1] else 1))
			if i > 1 and j > 1 and a[i - 1] == b[j - 2] and a[i - 2] == b[j - 1]:
				far = mini(far, rows[i - 2][j - 2] + 1)
			rows[i][j] = far
	return rows[a.length()][b.length()]


static func _load() -> void:
	if not _by_id.is_empty():
		return
	var path := (ModTags as Script).resource_path.get_base_dir().path_join(FILE)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY or typeof(data.get("groups")) != TYPE_ARRAY:
		push_error("[mods] no tag vocabulary at %s" % path)
		return
	_groups = data.groups
	for group: Dictionary in _groups:
		for entry: Dictionary in group.tags:
			_by_id[entry.id] = entry.merged({"group": group.id})
