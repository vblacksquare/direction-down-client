class_name ModContents
extends RefCounted
## What a mod really brings, read from the text of its scripts and never by running them: how many things of each kind
## it registers, the status effects its code names, the hooks it listens to and whether it changes what was already
## there. The client carries a copy and reads strangers' code with it, so this names no autoload and no class but
## ModTags. It is a best effort: what is built while the game runs (an id put together from parts, a list made by a
## function) is left out or counted once.

## The kinds counted in "adds", which are tags of ModTags too, by the ModApi method that registers them.
const KINDS := {
	"character": "character", "item": "item", "ability": "ability", "enemy": "enemy", "planet": "planet",
	"map_object": "map", "level_piece": "map", "level_blocks": "map", "level_scatter": "map", "camp": "map",
	"mode": "mode", "screen": "interface", "ui_theme": "interface", "look": "look", "skin": "look",
	"level_textures": "look", "level_vista": "look", "sound": "sound", "music": "sound", "ambience": "sound",
}
## Kinds that say what a mod is about. The others (screens, looks, sounds) dress it, and are tags only if alone.
const CONTENT := ["character", "item", "ability", "enemy", "boss", "map", "planet", "mode"]
## ModApi methods that change what the game or another mod already has.
const OVERRIDES := ["patch", "remove", "movement", "dials", "rules", "fauna", "journey"]
## ModApi methods that are a mechanic by themselves.
const METHOD_TAGS := {"currency": "currency", "team": "teams", "weather": "weather", "difficulty": "difficulty",
	"threat": "difficulty", "movement": "movement", "platform_drive": "movement"}
## Calls on anything else (World, Barriers, a trigger) that show a mechanic or an effect.
const CALL_TAGS := {"spawn_ally": "summon", "set_character": "transform"}
const HOOK_TAGS := {"move.velocity": "movement", "move.after": "movement", "camera.update": "camera"}
## Keys of a definition that show an effect or a mechanic.
const KEY_TAGS := {"lifesteal": "lifesteal", "spell_lifesteal": "lifesteal", "crit_chance": "crit", "crit_mult": "crit"}
## The order of the tags returned, the vocabulary's own.
const ORDER := ["character", "item", "ability", "enemy", "boss", "map", "planet", "mode", "interface", "look", "sound",
	"library", "movement", "summon", "currency", "trade", "teams", "transform", "camera", "weather", "difficulty"]
## Limits, so that a stranger's file cannot hold a reader up: bytes of one script, and things counted of one call.
const MAX_SOURCE := 1 << 20
const MAX_TIMES := 500
const MAX_DEPTH := 4

const TOKEN := "(?<com>#[^\\n]*+)" \
	+ "|(?<str>r?(?:\"\"\"[\\s\\S]*?\"\"\"|'''[\\s\\S]*?'''|\"(?:[^\"\\\\\\n]++|\\\\.)*+\"|'(?:[^'\\\\\\n]++|\\\\.)*+'))" \
	+ "|(?<id>[A-Za-z_]\\w*+)|(?<num>\\d[\\w.]*+)|(?<cont>\\\\\\r?\\n)|(?<nl>\\n)|(?<ws>[ \\t\\r]++)|(?<p>.)"

enum { WORD, STRING, NUMBER, PUNCT }


## One script, as tokens.
class Source:
	var kind := PackedByteArray()
	## The token's text; of a string, what is between its quotes.
	var text := PackedStringArray()
	## The indent of the token's line.
	var indent := PackedInt32Array()
	## 1 for the first token of a line that is in no bracket: where a block can end.
	var first := PackedByteArray()
	## Bracket index -> the index of the one that closes it.
	var closes := {}
	## Name -> [from, to, ...] of the literal values it was given by `var` or `const`.
	var literals := {}
	## {"name", "params", "from", "to"}: named functions, and lambdas kept in a variable.
	var funcs: Array = []
	## {"var", "over": [from, to], "from", "to"}.
	var loops: Array = []


## sources: path in the mod -> text of a .gd file. Returns {"adds": {kind: count}, "effects": [ids], "hooks": [names],
## "overrides": bool, "tags": [tag ids that follow from all of it]}.
static func scan(sources: Dictionary[String, String]) -> Dictionary:
	var scripts: Array[Source] = []
	var paths := sources.keys()
	paths.sort()
	for path: String in paths:
		if sources[path].length() <= MAX_SOURCE:
			scripts.append(_read(sources[path]))
	# Constants of one script are named by the others: the last word of the name is enough to find them.
	var strings := {}
	for s in scripts:
		for i in s.text.size() - 2:
			if s.text[i] == "const" and s.kind[i + 1] == WORD:
				var j := i + 2
				while j < s.text.size() and s.text[j] in [":", "=", "String", "StringName", "&"]:
					j += 1
				if j < s.text.size() and s.kind[j] == STRING:
					strings[s.text[i + 1]] = s.text[j]
	var found := {"adds": {}, "effects": {}, "hooks": {}, "overrides": false, "tags": {}, "declares": false}
	for s in scripts:
		_scan_source(s, strings, found)
	var adds := {}
	for kind: String in ORDER:
		if found.adds.get(kind, 0) > 0:
			adds[kind] = found.adds[kind]
	var tags: Dictionary = found.tags
	var content := adds.keys().any(func(k: String) -> bool: return k in CONTENT)
	for kind: String in adds:
		if kind in CONTENT or not content:
			tags[kind] = true
	if adds.is_empty() and found.declares:
		tags["library"] = true
	var effects: Array = found.effects.keys()
	effects.sort()
	for id: String in effects:
		var tag := id.replace("_", "-")
		if ModTags.group_of(tag) == "effect":
			tags[tag] = true
	var hooks: Array = found.hooks.keys()
	hooks.sort()
	var ordered: Array = ORDER.filter(func(t: String) -> bool: return tags.has(t))
	var rest: Array = tags.keys().filter(func(t: String) -> bool: return t not in ORDER)
	rest.sort()
	return {"adds": adds, "effects": effects, "hooks": hooks, "overrides": found.overrides, "tags": ordered + rest}


static func _scan_source(s: Source, strings: Dictionary, found: Dictionary) -> void:
	var n := s.text.size()
	# Names that are the mod's API: "api" and whatever a function takes as one.
	var apis := {"api": true, "_api": true}
	for i in n - 2:
		if s.text[i + 1] == ":" and s.text[i + 2] == "ModApi" and s.kind[i] == WORD:
			apis[s.text[i]] = true
	for i in n:
		if s.kind[i] == STRING:
			_scan_key(s, i, strings, found)
			continue
		if s.kind[i] != WORD:
			continue
		var word := s.text[i]
		# A patch script's methods: before_X, after_X, around_X of the object it changes.
		if word == "func" and i + 3 < n and s.text[i + 3] == "self_" \
				and (s.text[i + 1].begins_with("before_") or s.text[i + 1].begins_with("after_")
				or s.text[i + 1].begins_with("around_")):
			found.overrides = true
		if i + 1 >= n or s.text[i + 1] != "(" or i == 0 or s.text[i - 1] != "." or not s.closes.has(i + 1):
			continue
		var on := s.text[i - 2] if i >= 2 else ""
		var args := _split(s, i + 1)
		if apis.has(on):
			_scan_api(s, i, args, apis, strings, found)
		if CALL_TAGS.has(word):
			found.tags[CALL_TAGS[word]] = true
		# Effects put on a body: Effects.apply(world, source, target, id), and of a trigger t.apply(body, id), t.buff(id).
		if word == "apply" and on == "Effects" and args.size() > 3:
			_effect(s, args[3], strings, found)
		elif word == "apply" and on in ["t", "trigger"] and args.size() > 1:
			_effect(s, args[1], strings, found)
		elif word == "buff" and on in ["t", "trigger"] and not args.is_empty():
			_effect(s, args[0], strings, found)
		if (word == "add" and on == "Barriers") or (word == "barrier" and on in ["t", "trigger"]):
			found.tags["barrier"] = true
		if word == "heal" and on in ["t", "trigger"]:
			found.tags["heal"] = true
		# Winning an enemy over to the players.
		if word == "set_side" and args.size() > 1 and _string(s, args[1], strings) == "players":
			found.tags["mind-control"] = true
		if word == "add" and on == "platforms":
			found.tags["movement"] = true


## A call of the mod's API, `at` the method's name.
static func _scan_api(s: Source, at: int, args: Array, apis: Dictionary, strings: Dictionary, found: Dictionary) -> void:
	var method := s.text[at]
	if method in OVERRIDES:
		found.overrides = true
	if METHOD_TAGS.has(method):
		found.tags[METHOD_TAGS[method]] = true
	if method == "declare":
		found.declares = true
	if method == "on" and not args.is_empty():
		var event := _string(s, args[0], strings)
		if event != "":
			_hook(event, found)
	if method == "effect" and not args.is_empty():
		var id := _entry(s, args[0], "id")
		if not id.is_empty():
			_effect(s, id, strings, found)
	if method == "mode" and not args.is_empty():
		var hooks := _entry(s, args[0], "hooks")
		if not hooks.is_empty() and s.text[hooks[0]] == "{":
			for key: String in _entries(s, hooks[0]):
				_hook(key, found)
	if method == "map_object" and not args.is_empty() and not _entry(s, args[0], "choices").is_empty():
		found.tags["trade"] = true
	if not KINDS.has(method):
		return
	for flags: Dictionary in _made(s, at, args, apis, 0):
		if flags.get("hidden", false) or flags.get("archived", false) or flags.get("unpickable", false):
			continue
		var kind: String = "boss" if method == "enemy" and flags.get("boss", false) else KINDS[method]
		found.adds[kind] = mini(found.adds.get(kind, 0) + 1, MAX_TIMES)


static func _hook(event: String, found: Dictionary) -> void:
	found.hooks[event] = true
	if HOOK_TAGS.has(event):
		found.tags[HOOK_TAGS[event]] = true


static func _effect(s: Source, span: Array, strings: Dictionary, found: Dictionary) -> void:
	var id := _string(s, span, strings)
	if ModTags.well_formed(id.replace("_", "-")):
		found.effects[id] = true


## A key of a dictionary: "effect": "burn", "hit_effects": {"bleed": 1}, "lifesteal": 4.0.
static func _scan_key(s: Source, i: int, strings: Dictionary, found: Dictionary) -> void:
	if i + 2 >= s.text.size() or s.text[i + 1] != ":":
		return
	var key := s.text[i]
	if KEY_TAGS.has(key):
		found.tags[KEY_TAGS[key]] = true
	elif key == "hit_effects" and s.text[i + 2] == "{" and s.closes.has(i + 2):
		for id: String in _entries(s, i + 2):
			if ModTags.well_formed(id.replace("_", "-")):
				found.effects[id] = true
	elif key == "effect":
		# How an enemy appears names a visual effect, not a status.
		for back in range(i - 1, maxi(i - 40, 0), -1):
			if s.text[back] == "appear":
				return
			if s.text[back] == "}":
				break
		if s.kind[i + 2] == STRING or (s.kind[i + 2] == WORD and strings.has(s.text[i + 2])):
			_effect(s, [i + 2, i + 3], strings, found)


# --- How many things one call makes ----------------------------------------------

## One Dictionary of flags for every thing the call at `at` registers: of a definition written out, one; in a loop over
## a list, one for each of it; in a helper that takes what to register, one for each call of the helper.
static func _made(s: Source, at: int, args: Array, apis: Dictionary, depth: int) -> Array:
	var function := _innermost(s.funcs, at)
	var names := {}
	for arg: Array in args:
		_words(s, arg, names)
	# What the local variables among them were made of.
	for name: String in names.keys():
		for value: Array in _values(s, name, at):
			_words(s, value, names)
	var flags := {}
	for arg: Array in args:
		_merge(flags, _flags(s, arg, function, at))
	if not function.is_empty():
		# What the body mixes into the definition: d.merge(own).
		for i in range(function.from, function.to):
			if s.text[i] == "merge" and s.text[i + 1] == "(" and s.closes.has(i + 1) and i >= 2 and names.has(s.text[i - 2]):
				for mixed: Array in _split(s, i + 1):
					_merge(flags, _flags(s, mixed, function, i))
	var out: Array = [flags]
	if not function.is_empty() and depth < MAX_DEPTH \
			and function.params.any(func(p: String) -> bool: return names.has(p) and not apis.has(p)):
		var sites := _sites(s, function)
		if not sites.is_empty():
			out = []
			for site: Array in sites:
				var given := _split(s, site[1])
				var handed := _handed(s, function, given, flags.get("from", {}))
				for made: Dictionary in _made(s, site[0], given, apis, depth + 1):
					if out.size() >= MAX_TIMES:
						break
					var both := flags.duplicate(true)
					_merge(both, made)
					_merge(both, handed)
					out.append(both)
	var times := 1
	for loop: Dictionary in s.loops:
		if at >= loop.from and at < loop.to and names.has(loop.var) \
				and (function.is_empty() or loop.from >= function.from):
			times = mini(times * _size(s, loop.over, at), MAX_TIMES)
	var all: Array = []
	for i in times:
		if all.size() >= MAX_TIMES:
			break
		all.append_array(out)
	return all


## The flags one call of a helper switches on: {flag: parameter} of its definition, and what the call gives for it.
static func _handed(s: Source, function: Dictionary, given: Array, from: Dictionary) -> Dictionary:
	var out := {}
	for flag: String in from:
		var k: int = function.params.find(from[flag])
		if k >= 0 and k < given.size() and s.text[given[k][0]] == "true":
			out[flag] = true
	return out


## Where a function is called in its own script: [index of its name, index of the bracket].
static func _sites(s: Source, function: Dictionary) -> Array:
	var out: Array = []
	for i in s.text.size() - 1:
		# Not someone else's member of the same name (a lambda called "call" beside every x.call()).
		if s.text[i] != function.name or s.kind[i] != WORD or (i >= function.from and i < function.to) \
				or (i > 0 and (s.text[i - 1] == "func" or (s.text[i - 1] == "." and (i < 2 or s.text[i - 2] != "self")))):
			continue
		var open := i + 1
		if s.text[open] == "." and open + 1 < s.text.size() and s.text[open + 1] in ["call", "bind", "call_deferred"]:
			open += 2
		if open < s.text.size() and s.text[open] == "(" and s.closes.has(open):
			out.append([i, open])
	return out


static func _flags(s: Source, span: Array, function: Dictionary, at: int) -> Dictionary:
	var out := {}
	if span[0] >= span[1]:
		return out
	var values: Array = [span]
	if span[1] - span[0] == 1 and s.kind[span[0]] == WORD:
		values = _values(s, s.text[span[0]], at)
	for value: Array in values:
		if s.text[value[0]] != "{":
			continue
		var entries := _entries(s, value[0])
		for key: String in ["hidden", "archived"]:
			if not entries.has(key):
				continue
			var said: String = s.text[entries[key][0]]
			if said == "true":
				out[key] = true
			# Handed in by the caller of a helper: _card(..., archived).
			elif not function.is_empty() and said in function.params:
				out.get_or_add("from", {})[key] = said
		if entries.has("selectable") and s.text[entries.selectable[0]] == "false":
			out["unpickable"] = true
		if entries.has("boss") and (s.text[entries.boss[0]] != "{" or not _entries(s, entries.boss[0]).is_empty()):
			out["boss"] = true
	return out


static func _merge(into: Dictionary, from: Dictionary) -> void:
	for key: String in from:
		if key == "from":
			into.get_or_add(key, {}).merge(from[key])
		else:
			into[key] = into.get(key, false) or from[key]


## The literal values `name` was given in the function around `at`, or else in the script at large.
static func _values(s: Source, name: String, at: int) -> Array:
	var all: Array = s.literals.get(name, [])
	if all.is_empty():
		return all
	# The nearest one before it, in the same function or in one around it (a lambda sees what is outside it).
	var best: Array = []
	for value: Array in all:
		var home := _innermost(s.funcs, value[0])
		if not home.is_empty() and value[0] < at and at >= home.from and at < home.to:
			best = value
	if not best.is_empty():
		return [best]
	return all.filter(func(v: Array) -> bool: return _innermost(s.funcs, v[0]).is_empty())


## How many things a loop goes over, 1 if that cannot be told from the text.
static func _size(s: Source, over: Array, at: int) -> int:
	var from: int = over[0]
	if from >= over[1]:
		return 1
	if s.kind[from] == NUMBER:
		return maxi(int(s.text[from]), 1)
	if s.text[from] == "range" and from + 2 < s.text.size() and s.kind[from + 2] == NUMBER and s.text[from + 3] == ")":
		return maxi(int(s.text[from + 2]), 1)
	if s.text[from] in ["[", "{"] and s.closes.has(from):
		return maxi(_split(s, from).size(), 1)
	if s.kind[from] == WORD:
		var values := _values(s, s.text[from], at)
		if not values.is_empty() and s.closes.has(values[0][0]):
			return maxi(_split(s, values[0][0]).size(), 1)
	return 1


## The words of a stretch of code that are not someone's members.
static func _words(s: Source, span: Array, into: Dictionary) -> void:
	for i in range(span[0], span[1]):
		if s.kind[i] == WORD and (i == 0 or s.text[i - 1] != "."):
			into[s.text[i]] = true


## The string a stretch of code is: written out, or a constant. "" otherwise.
static func _string(s: Source, span: Array, strings: Dictionary) -> String:
	if span[0] >= span[1]:
		return ""
	var last: int = span[1] - 1
	if last == span[0] and s.kind[last] == STRING:
		return s.text[last]
	if last - span[0] == 1 and s.text[span[0]] == "&" and s.kind[last] == STRING:
		return s.text[last]
	# A constant, maybe of another script: Pack.BURN.
	if s.kind[last] == WORD and (last == span[0] or s.text[last - 1] == "."):
		return strings.get(s.text[last], "")
	return ""


## The range of the value of `key` in the dictionary written at `span`, [] if there is none.
static func _entry(s: Source, span: Array, key: String) -> Array:
	if span[0] >= span[1] or s.text[span[0]] != "{" or not s.closes.has(span[0]):
		return []
	return _entries(s, span[0]).get(key, [])


## The dictionary whose bracket is at `open`: key -> [from, to] of its value.
static func _entries(s: Source, open: int) -> Dictionary:
	var out := {}
	for item: Array in _split(s, open):
		var from: int = item[0]
		if from + 2 < item[1] and s.text[from + 1] in [":", "="] and s.kind[from] != PUNCT:
			out[s.text[from]] = [from + 2, item[1]]
	return out


## What stands between the bracket at `open` and the one that closes it, cut at its commas: [from, to] each.
static func _split(s: Source, open: int) -> Array:
	var out: Array = []
	var close: int = s.closes.get(open, open)
	var from := open + 1
	var i := from
	while i < close:
		if s.kind[i] == PUNCT and s.closes.has(i):
			i = s.closes[i]
		elif s.kind[i] == PUNCT and s.text[i] == ",":
			out.append([from, i])
			from = i + 1
		i += 1
	if from < close:
		out.append([from, close])
	return out


static func _innermost(blocks: Array, at: int) -> Dictionary:
	var out := {}
	for block: Dictionary in blocks:
		if at >= block.from and at < block.to and (out.is_empty() or block.from >= out.from):
			out = block
	return out


# --- Reading the text -------------------------------------------------------------

static func _read(code: String) -> Source:
	var s := Source.new()
	var pattern := RegEx.create_from_string(TOKEN)
	var open: Array[int] = []
	var indent := 0
	var line_start := true
	for found: RegExMatch in pattern.search_all(code):
		var token := found.get_string()
		var kind := PUNCT
		if found.get_start("ws") >= 0:
			if line_start:
				indent = token.length()
			continue
		if found.get_start("nl") >= 0:
			line_start = true
			indent = 0
			continue
		if found.get_start("com") >= 0 or found.get_start("cont") >= 0:
			continue
		if found.get_start("str") >= 0:
			kind = STRING
			token = token.trim_prefix("r")
			var quote := 3 if token.begins_with("\"\"\"") or token.begins_with("'''") else 1
			token = token.substr(quote, token.length() - quote * 2)
		elif found.get_start("id") >= 0:
			kind = WORD
		elif found.get_start("num") >= 0:
			kind = NUMBER
		var at := s.text.size()
		# A function at the margin starts afresh, whatever a broken line above left open.
		if line_start and indent == 0 and token in ["func", "static", "class"]:
			open.clear()
		s.first.append(1 if line_start and open.is_empty() else 0)
		s.kind.append(kind)
		s.text.append(token)
		s.indent.append(indent)
		line_start = false
		if kind == PUNCT:
			if token in ["(", "[", "{"]:
				open.append(at)
			elif token in [")", "]", "}"] and not open.is_empty():
				s.closes[open.pop_back()] = at
	_index(s)
	return s


## Finds the functions, the loops and the variables given a literal.
static func _index(s: Source) -> void:
	var n := s.text.size()
	for i in n:
		if s.kind[i] != WORD or i + 2 >= n:
			continue
		var word := s.text[i]
		if word in ["var", "const"] and s.kind[i + 1] == WORD:
			var j := i + 2
			while j < n and j < i + 12 and s.text[j] not in ["=", "func"] and (j == i + 2 or s.first[j] == 0):
				j += 1
			if j + 1 < n and s.text[j] == "=":
				if s.text[j + 1] in ["{", "["] and s.closes.has(j + 1):
					var values: Array = s.literals.get_or_add(s.text[i + 1], [])
					values.append([j + 1, s.closes[j + 1] + 1])
				elif s.text[j + 1] == "func" and j + 2 < n and s.text[j + 2] == "(" and s.first[i] == 1:
					_function(s, s.text[i + 1], i, j + 2)
		elif word == "func" and s.kind[i + 1] == WORD and s.text[i + 2] == "(":
			_function(s, s.text[i + 1], i, i + 2)
		elif word == "for" and s.first[i] == 1:
			var in_at := i + 2
			while in_at < n and s.text[in_at] != "in" and s.first[in_at] == 0:
				in_at += 1
			if in_at >= n or s.text[in_at] != "in":
				continue
			var colon := _colon(s, in_at + 1)
			if colon < 0:
				continue
			s.loops.append({"var": s.text[i + 1], "over": [in_at + 1, colon], "from": colon + 1,
				"to": _block_end(s, colon + 1, s.indent[i])})


## The function whose header starts at `at` and whose parameters open at `open`.
static func _function(s: Source, name: String, at: int, open: int) -> void:
	if not s.closes.has(open):
		return
	var params: Array = []
	for item: Array in _split(s, open):
		params.append(s.text[item[0]])
	var colon := _colon(s, s.closes[open] + 1)
	if colon >= 0:
		s.funcs.append({"name": name, "params": params, "from": colon + 1,
			"to": _block_end(s, colon + 1, s.indent[at])})


## The colon that ends a header, looked for from `from` outside brackets; -1 if there is none.
static func _colon(s: Source, from: int) -> int:
	var i := from
	while i < s.text.size():
		if s.kind[i] == PUNCT:
			if s.text[i] == ":":
				return i
			i = s.closes.get(i, i)
		i += 1
	return -1


## Where a block that starts at `from` ends: the first line indented no more than its header.
static func _block_end(s: Source, from: int, header: int) -> int:
	for i in range(from, s.text.size()):
		if s.first[i] == 1 and s.indent[i] <= header:
			return i
	return s.text.size()
