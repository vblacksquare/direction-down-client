extends "res://tests/lib/case.gd"
## The search of the catalogue: words in both languages, beginnings and typing mistakes, the best match first, tags and
## their counts, orders; a list without the new keys and one with hostile words; and 2000 mods in good time.

var list: Array


func run() -> void:
	ClientConfig.repo = "owner/repo"
	list = ModStore.clean([
		_mod("hook", "Небесный крюк", "Tin Orchard", ["ability", "grapple"],
			{"ru": "Зацепиться тросом и качаться.", "en": "Swing on a tether."},
			{"downloads": 900, "stars": 3, "created": "2026-10-01", "updated": "2026-12-20", "official": false}),
		_mod("frost", "Frostbite Lantern", "moss", ["item", "freeze"],
			{"ru": "Фонарь, чей свет студит.", "en": "A lantern that chills."},
			{"downloads": 50, "stars": 40, "created": "2026-12-01", "updated": "2026-12-02",
				"auto_tags": ["slow"]}),
		_mod("embers", "Угольки", "moss", ["item", "burn"], {"ru": "Поджигает всё вокруг. Крюк не нужен."},
			{"downloads": 500, "created": "2026-11-01", "updated": "2026-12-24", "official": true,
				"contents": {"adds": {"item": 3, "enemy": 1}, "effects": ["burn", "shift_rush"], "overrides": true}}),
		_mod("arena", "Arena of Echoes", "Someone", ["mode", "teams", "lantern-fight"], "Two teams fight.",
			{"downloads": 10, "created": "2026-09-01", "updated": "2026-09-02"}),
	], "")
	_words()
	_tags_and_orders()
	_old_and_hostile()
	_many()


func _mod(id: String, name: String, author: String, tags: Array, description: Variant, more: Dictionary) -> Dictionary:
	var entry := {"id": id, "name": name, "author": author, "tags": tags, "description": description,
		"repo": "%s/%s" % [author.replace(" ", "-"), id],
		"versions": [{"version": "1.0.0", "url": "https://github.com/a/b.pck", "sha256": "0".repeat(64),
			"date": "2026-12-01"}]}
	entry.merge(more, true)
	return entry


func _found(text: String, tags: Array = [], order: String = "relevance") -> Array:
	return ModSearch.of(list).query(text, tags, order).found.map(func(e: Dictionary) -> String: return e.id)


func _words() -> void:
	# By name first, then by what only the description says.
	eq(_found("крюк"), ["hook", "embers"], "a word of the name before one of the description")
	eq(_found("КРЮК"), ["hook", "embers"], "any case")
	eq(_found("небес"), ["hook"], "a beginning")
	eq(_found("крюки")[0], "hook", "an ending")
	eq(_found("фростбайт"), [], "nothing like it")
	eq(_found("frost")[0], "frost", "the name")
	eq(_found("frotsbite"), ["frost"], "letters swapped")
	eq(_found("lantren")[0], "frost", "a letter off")
	eq(_found("угольк"), ["embers"], "a beginning of the name")
	eq(_found("огонь"), ["embers"], "a tag by another word of it")
	eq(_found("fire"), ["embers"], "and in the other language")
	eq(_found("freeze"), ["frost"], "a tag's id")
	eq(_found("замедление"), ["frost"], "a tag found in the pack, not named by the author")
	eq(_found("замедлние"), ["frost"], "and mistyped")
	eq(_found("grappling"), ["hook"], "a word of the vocabulary")
	eq(_found("командный"), ["arena"], "a word with an ending of its own")
	eq(_found("moss фонарь"), ["frost"], "every word has to be found")
	eq(_found("moss крюк"), ["embers"], "each word in its own place")
	eq(_found("tin orchard"), ["hook"], "the author")
	eq(_found("tether"), ["hook"], "the description, in the other language")
	eq(_found("свет"), ["frost"], "ё and е are one")
	eq(_found("всё"), _found("все"), "also as typed")
	eq(_found("lantern")[0], "frost", "the name before a free tag")
	eq(_found("lantern"), ["frost", "arena"], "a free tag is found too")
	eq(_found("shift"), ["embers"], "an effect of the pack's own")
	eq(_found("zzzzzzz"), [], "no such thing")
	eq(_found("  ").size(), 4, "no words: all")
	eq(_found("(.*)[\\").size(), 4, "signs are no words")


func _tags_and_orders() -> void:
	var all: Dictionary = ModSearch.of(list).query("", [], "relevance")
	eq(int(all.counts.item), 2, "two with items")
	eq(int(all.counts.get("slow", 0)), 1, "one that slows")
	var items: Dictionary = ModSearch.of(list).query("", ["item"], "relevance")
	eq(items.found.size(), 2, "narrowed")
	eq(int(items.counts.get("burn", 0)), 1, "counts under the filter")
	eq(int(items.counts.get("mode", 0)), 0, "none of those")
	eq(_found("", ["item", "slow"]), ["frost"], "several at once, the pack's too")
	eq(_found("крюк", ["item"]), ["embers"], "with words")
	eq(_found("", [], "relevance"), ["embers", "hook", "frost", "arena"], "the game's own first, then the popular")
	eq(_found("", [], "popular"), ["hook", "embers", "frost", "arena"], "popular")
	eq(_found("", [], "new"), ["frost", "embers", "hook", "arena"], "new")
	eq(_found("", [], "updated"), ["embers", "hook", "frost", "arena"], "updated")
	eq(_found("", [], "name"), ["arena", "frost", "hook", "embers"], "by name")
	eq(ModSearch.of(list).query("", [], "name", {"hook": true}).found.size(), 1, "only the allowed")


func _old_and_hostile() -> void:
	# A list the game's release wrote: none of the new keys.
	var old := ModStore.clean([{"id": "example_hook", "name": "Hook", "repo": "Owner/hook", "tags": ["items"],
		"description": {"ru": "Крюк"}, "versions": [{"version": "1.0.0", "url": "x.pck", "sha256": "0".repeat(64),
			"date": "2026-12-24"}]}], "https://github.com/owner/repo/releases/download/index/mods.json")
	eq(old.size(), 1, "read")
	var entry: Dictionary = old[0]
	eq([entry.official, entry.featured, entry.stars, entry.downloads], [true, false, 0, 0], "what it does not say")
	eq([entry.updated, entry.created, entry.contents, entry.auto_tags], ["2026-12-24", "", {}, []], "nor this")
	eq(ModSearch.of(old).query("hook").found.size(), 1, "and searched")
	var nasty := "Fire\u202egnp.exe\u0007\n[color=red]red[/color]\u200b Z" + "\u0301".repeat(40)
	var bad := ModStore.clean([{"id": "bad", "name": nasty, "author": "x".repeat(500), "repo": "javascript:alert(1)",
		"description": {"ru": "a\n\nb\u001b[31m"}, "stars": "many", "downloads": -5, "updated": "<b>",
		"official": "yes", "tags": ["ok", "Not A Tag", 7], "auto_tags": "no", "contents": {"adds": {"item": "3"},
			"effects": [{}, "burn"]}, "versions": [{"version": "1", "url": "x", "sha256": "0".repeat(64),
			"notes": "n".repeat(5000)}]}], "")[0] as Dictionary
	for text: String in [bad.name, bad.author, bad.description.ru, bad.versions[0].notes]:
		check(not ("\u202e" in text or "\u200b" in text or "\u0007" in text or "\u001b" in text), "cleaned: " + text)
	check("\n" not in bad.name and bad.name.length() <= 60, "one short line: " + bad.name)
	check("\u0301\u0301\u0301" not in bad.name, "no tower of marks")
	eq(bad.author.length(), 40, "the author cut")
	eq(bad.versions[0].notes.length(), 600, "the notes cut")
	eq([bad.repo, bad.stars, bad.downloads, bad.official, bad.updated], ["", 0, 0, false, ""], "nonsense")
	eq([bad.tags, bad.auto_tags, bad.contents.adds, bad.contents.effects], [["ok"], [], {}, ["burn"]], "lists")
	# A picture is not unpacked before its size is known.
	var image := Image.create(8, 6, false, Image.FORMAT_RGB8)
	for data: PackedByteArray in [image.save_png_to_buffer(), image.save_jpg_to_buffer(), image.save_webp_to_buffer()]:
		eq(ModStore.picture_size(data), Vector2i(8, 6), "the size from its first bytes")
	var huge := image.save_png_to_buffer()
	huge[16] = 0x7F
	var path := work.path_join("huge.png")
	write(path, huge)
	check(ModStore.load_image(path) == null, "too many pixels")


## 2000 mods: what a player waits for. The limits are wide, for a slow machine under load; the times are printed.
func _many() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var tags: Array = []
	for group: Dictionary in ModTags.groups():
		tags.append_array(group.tags.map(func(t: Dictionary) -> String: return t.id))
	var syllables := ["ka", "ro", "ven", "tul", "mi", "zar", "но", "ры", "ста", "вел", "гор", "ша", "ден", "лу", "fen",
		"qui"]
	var word := func() -> String:
		var out := ""
		for i in rng.randi_range(2, 4):
			out += syllables[rng.randi() % syllables.size()]
		return out
	var vocabulary: Array = []
	for i in 4000:
		vocabulary.append(word.call())
	var sentence := func(n: int) -> String:
		return " ".join(range(n).map(func(_i: int) -> String: return vocabulary[rng.randi() % vocabulary.size()]))
	var raw: Array = []
	for i in 2000:
		raw.append(_mod("mod_%d" % i, sentence.call(2).capitalize(), word.call(),
			[tags[rng.randi() % tags.size()], tags[rng.randi() % tags.size()], tags[rng.randi() % tags.size()]],
			{"ru": sentence.call(14), "en": sentence.call(14)},
			{"downloads": rng.randi() % 5000, "stars": rng.randi() % 100}))
	var began := Time.get_ticks_usec()
	var big := ModStore.clean(raw, "")
	var cleaned := Time.get_ticks_usec()
	var search := ModSearch.of(big)
	search.query("")
	var indexed := Time.get_ticks_usec()
	print("search: 2000 mods: cleaned in %d ms, indexed in %d ms, %d different words" % [(cleaned - began) / 1000,
		(indexed - cleaned) / 1000, search._words.size()])
	for text: String in ["", "k", "крюк", "зарлумигорден", "karoventul fen", "замедлние", "qqqqqqqqqqqq"]:
		var from := Time.get_ticks_usec()
		var result := search.query(text, [], "relevance")
		var took := (Time.get_ticks_usec() - from) / 1000.0
		print("search: \"%s\": %d found in %.1f ms" % [text, result.found.size(), took])
		check(took < 400.0, "quick: \"%s\" took %.0f ms" % [text, took])
	check(indexed - cleaned < 3000000, "indexed in good time")
