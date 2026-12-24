class_name ModSearch
extends RefCounted
## Finds mods of the catalogue by words and tags, and orders them, all on this machine. An index is made once for a
## list: every different word of every entry, and where it stands. A query word then looks at each word once, however
## many mods there are.
##
## Words match whole, by their beginning ("замор" finds "заморозка") or with endings of their own ("крюки", "крюк");
## a word nothing answers to is taken for mistyped and matched to words a letter or two away. Every word of a query
## has to be found; the best match comes first. Names of tags and their other words count in both languages.

const ORDERS := ["relevance", "popular", "new", "updated", "name"]
## How much a word is worth by where it stands.
const NAME := 10.0
const TAG := 7.0
const ID := 6.0
const AUTHOR := 5.0
const TEXT := 2.0
const FIELDS := [NAME, TAG, ID, AUTHOR, TEXT]
## The most words of a query and letters of a word that are looked at.
const MOST_WORDS := 8
const MOST_LETTERS := 24

static var _kept: ModSearch

var entries: Array = []

var _words := PackedStringArray()
## Per word: entry * 8 + index into FIELDS.
var _places: Array[PackedInt32Array] = []
var _of_word: Dictionary = {}
var _tags: Array[Dictionary] = []
var _names := PackedStringArray()
## Order -> the entries' numbers in it.
var _sorted: Dictionary = {}
var _cut: RegEx
var _tag_words: Dictionary = {}


## The index of this list, the one made before if it is the same list.
static func of(list: Array) -> ModSearch:
	if _kept == null or not is_same(_kept.entries, list):
		_kept = ModSearch.new(list)
	return _kept


func _init(list: Array = []) -> void:
	entries = list
	_cut = RegEx.create_from_string("[\\p{L}\\p{M}\\p{N}]+")
	for i in list.size():
		var entry: Dictionary = list[i]
		var name := normalized(str(entry.get("name", "")))
		_names.append(name)
		_add(i, _split(name), 0)
		_add(i, _split(normalized(str(entry.get("id", "")))), 2)
		_add(i, _split(normalized(str(entry.get("author", "")))), 3)
		_add(i, _split(normalized(str(entry.get("repo", "")))), 3)
		var tags := {}
		for tag: Variant in (entry.get("tags", []) as Array) + (entry.get("auto_tags", []) as Array):
			tags[str(tag)] = true
		_tags.append(tags)
		for tag: String in tags:
			_add(i, _words_of(tag), 1)
		var contents: Variant = entry.get("contents")
		if contents is Dictionary:
			for effect: Variant in contents.get("effects", []):
				_add(i, _words_of(str(effect).replace("_", "-")), 1)
		var description: Variant = entry.get("description", "")
		var texts: Array = description.values() if description is Dictionary else [description]
		for text: Variant in texts:
			_add(i, _split(normalized(str(text))), 4)


## Lower case, with the two ways of writing "ё" made one.
static func normalized(text: String) -> String:
	return text.to_lower().replace("ё", "е")


## {"found": [entries, in order], "counts": {tag: how many of them have it}}.
## `tags`: each has to be on a found mod. `allowed`: null, or {id: anything} of the only ones that may be found.
func query(text: String, tags: Array = [], order: String = "relevance", allowed: Variant = null) -> Dictionary:
	var words := _split(normalized(text.left(200)))
	words = words.slice(0, MOST_WORDS)
	var scores := PackedFloat32Array()
	if not words.is_empty():
		scores = _score(words, normalized(text).strip_edges())
	var numbers := PackedInt32Array()
	var counts := {}
	for i in _order(order):
		if not words.is_empty() and scores[i] <= 0.0:
			continue
		var has := _tags[i]
		if not tags.all(func(t: Variant) -> bool: return has.has(t)):
			continue
		if allowed != null and not (allowed as Dictionary).has(entries[i].id):
			continue
		numbers.append(i)
		for tag: String in has:
			counts[tag] = int(counts.get(tag, 0)) + 1
	var found: Array = []
	if order == "relevance" and not words.is_empty():
		# By score; of two alike, as the list without words has them.
		var ranked: Array = []
		for place in numbers.size():
			ranked.append([-scores[numbers[place]], place, numbers[place]])
		ranked.sort()
		for row: Array in ranked:
			found.append(entries[row[2]])
	else:
		for i in numbers:
			found.append(entries[i])
	return {"found": found, "counts": counts}


func _add(entry: int, words: PackedStringArray, field: int) -> void:
	for word in words:
		var at: int = _of_word.get(word, -1)
		if at < 0:
			at = _words.size()
			_of_word[word] = at
			_words.append(word)
			_places.append(PackedInt32Array())
		var place := entry * 8 + field
		var places := _places[at]
		if places.is_empty() or places[places.size() - 1] != place:
			_places[at].append(place)


func _split(text: String) -> PackedStringArray:
	var out := PackedStringArray()
	for found in _cut.search_all(text):
		out.append(found.get_string().left(MOST_LETTERS))
	return out


## Every word a tag is found by: its id, its names and other words, in both languages.
func _words_of(tag: String) -> PackedStringArray:
	if not _tag_words.has(tag):
		var out := PackedStringArray()
		for phrase in ModTags.words_of(tag):
			out.append_array(_split(normalized(phrase)))
		_tag_words[tag] = out
	return _tag_words[tag]


## Per entry: how well it answers to all the words, 0 if one of them it does not.
func _score(words: PackedStringArray, whole: String) -> PackedFloat32Array:
	var total := PackedFloat32Array()
	total.resize(entries.size())
	var best := PackedFloat32Array()
	best.resize(entries.size())
	for n in words.size():
		best.fill(0.0)
		var matches := _matches(words[n])
		for at: int in matches:
			var quality: float = matches[at]
			for place in _places[at]:
				var i := place >> 3
				best[i] = maxf(best[i], quality * float(FIELDS[place & 7]))
		for i in entries.size():
			total[i] = 0.0 if best[i] <= 0.0 or (n > 0 and total[i] <= 0.0) else total[i] + best[i]
	for i in entries.size():
		if total[i] > 0.0:
			if _names[i].begins_with(whole):
				total[i] += 20.0
			elif whole in _names[i]:
				total[i] += 8.0
	return total


## {number of a word of the index: how well `typed` matches it}.
func _matches(typed: String) -> Dictionary:
	var out := {}
	var long := typed.length()
	for at in _words.size():
		var word := _words[at]
		if word == typed:
			out[at] = 1.0
		elif word.begins_with(typed):
			out[at] = 0.8
		elif typed.begins_with(word) and _is_ending(word.length(), long):
			out[at] = 0.7
		elif long >= 4 and typed in word:
			out[at] = 0.5
	if not out.is_empty() or long < 4:
		return out
	var slips := 1 if long < 8 else 2
	for at in _words.size():
		var word := _words[at]
		if word.length() < long - slips:
			continue
		var far := slips_between(typed, word, slips)
		if far <= slips:
			out[at] = 0.45 - 0.15 * (far - 1)
	return out


## Whether what was typed past a word of `stem` letters may be its ending ("крюки", "замедляет").
static func _is_ending(stem: int, typed: int) -> bool:
	var rest := typed - stem
	return (stem >= 4 and rest <= 3) or (stem >= 3 and rest <= 1) or (stem == 2 and rest <= 1 and typed >= 3)


## Letters to add, drop, change or swap to make `typed` into the word or into a beginning of it; more than `most`
## is told as `most` + 1.
static func slips_between(typed: String, word: String, most: int) -> int:
	var long := typed.length()
	var reach := mini(word.length(), long + most)
	# Most words share too few letters to be worth the table.
	var missing := 0
	var head := word.left(reach)
	for c in typed:
		if c not in head:
			missing += 1
			if missing > most:
				return most + 1
	var before := PackedInt32Array()
	var above := PackedInt32Array()
	var row := PackedInt32Array()
	above.resize(reach + 1)
	for j in reach + 1:
		above[j] = j
	for i in range(1, long + 1):
		row = PackedInt32Array()
		row.resize(reach + 1)
		row[0] = i
		var least := i
		for j in range(1, reach + 1):
			var cost := 0 if typed[i - 1] == word[j - 1] else 1
			var value := mini(mini(above[j] + 1, row[j - 1] + 1), above[j - 1] + cost)
			if i > 1 and j > 1 and typed[i - 1] == word[j - 2] and typed[i - 2] == word[j - 1]:
				value = mini(value, before[j - 2] + 1)
			row[j] = value
			least = mini(least, value)
		if least > most:
			return most + 1
		before = above
		above = row
	var best := most + 1
	for j in range(maxi(long - most, 1), reach + 1):
		best = mini(best, above[j])
	return best


func _order(order: String) -> PackedInt32Array:
	if order not in ORDERS:
		order = "relevance"
	if not _sorted.has(order):
		var rows: Array = []
		for i in entries.size():
			rows.append([_key(entries[i], order), _names[i], i])
		rows.sort_custom(func(a: Array, b: Array) -> bool:
			if a[0] != b[0]:
				return a[0] > b[0]
			var by_name := (a[1] as String).naturalnocasecmp_to(b[1])
			return a[2] < b[2] if by_name == 0 else by_name < 0)
		var out := PackedInt32Array()
		for row: Array in rows:
			out.append(row[2])
		_sorted[order] = out
	return _sorted[order]


## What an entry is ordered by, the greater first; "" leaves it to the names.
static func _key(entry: Dictionary, order: String) -> String:
	var popular := "%012d" % (int(entry.get("downloads", 0)) + 10 * int(entry.get("stars", 0)))
	match order:
		"popular": return popular
		"new": return str(entry.get("created", ""))
		"updated": return str(entry.get("updated", ""))
		"name": return ""
	# With no words to be relevant to: the ones the owner puts forward, the game's own, then by what players take.
	return "%d%d%s" % [int(bool(entry.get("featured", false))), int(bool(entry.get("official", false))), popular]
