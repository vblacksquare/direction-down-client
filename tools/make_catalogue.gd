extends SceneTree
## Makes the mod catalogue of the index release from mod packs (CatalogueBuilder, which says the options).


func _init() -> void:
	var args: Dictionary = {}
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var kv := a.substr(2).split("=", true, 1)
			args[kv[0]] = kv[1] if kv.size() > 1 else "true"
	var error := CatalogueBuilder.build(args)
	if error != "":
		printerr("make_catalogue: " + error)
	quit(0 if error == "" else 1)
