extends SceneTree
## What the mods of the catalogue add, for the crawler (tools/catalogue): the game's own ModContents reads the texts of
## their scripts. It is given texts and no pack, so nothing of a mod is loaded or run.
##
## godot --headless --path . --script res://tools/scan_contents.gd -- --in=FILE --out=FILE
## FILE of --in: {key: {path in the mod: text}}; of --out: {key: what ModContents.scan returns}.


func _init() -> void:
	var args: Dictionary = {}
	for a: String in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(str(args.get("in", ""))))
	var out := FileAccess.open(str(args.get("out", "")), FileAccess.WRITE)
	if not data is Dictionary or out == null:
		printerr("scan_contents: --in and --out are files")
		quit(1)
		return
	var found: Dictionary = {}
	for key: String in data:
		var sources: Dictionary[String, String] = {}
		for path: String in data[key]:
			sources[path] = str(data[key][path])
		found[key] = ModContents.scan(sources)
	out.store_string(JSON.stringify(found))
	quit(0)
