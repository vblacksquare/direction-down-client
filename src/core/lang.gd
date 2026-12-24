class_name Lang
## The client's texts (lang/<locale>.json) and, for what the shared mod code says, the game's own (shared/lang/, copied
## by tools/sync.sh). Russian is the main language, as in the game.

const MAIN := "ru"
const FOLDERS := ["res://shared/lang", "res://lang"]  # the client's own win

static var _loaded: Dictionary = {}


static func load_all() -> void:
	if not _loaded.is_empty():
		return
	for folder: String in FOLDERS:
		for file in DirAccess.get_files_at(folder):
			if file.get_extension() != "json":
				continue
			var locale := file.get_basename()
			var data := JsonFile.read(folder.path_join(file))
			if not _loaded.has(locale):
				var t := Translation.new()
				t.locale = locale
				_loaded[locale] = t
				TranslationServer.add_translation(t)
			for key: String in data:
				(_loaded[locale] as Translation).add_message(key, str(data[key]))
	TranslationServer.set_locale(choose(str(Prefs.values.language)))


## The languages the client has texts of its own in: locale -> its name.
static func offered() -> Dictionary:
	var out := {}
	for file in DirAccess.get_files_at("res://lang"):
		if file.get_extension() == "json":
			out[file.get_basename()] = str(JsonFile.read("res://lang".path_join(file)).get("LANGUAGE_NAME",
				file.get_basename()))
	return out


## The chosen language, else the one the game is played in, else the system's, else English where that is neither.
static func choose(chosen: String) -> String:
	var have := offered()
	for locale: String in [chosen, Saves.game_language(), OS.get_locale_language()]:
		if have.has(locale):
			return locale
	return MAIN if OS.get_locale_language() in ["ru", "uk", "be", "kk", ""] else "en"


static func set_language(locale: String) -> void:
	Prefs.set_value("language", locale)
	TranslationServer.set_locale(choose(locale))
