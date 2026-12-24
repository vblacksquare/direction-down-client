extends SceneTree
## Says how much a player of one release downloads to get another, per platform, from the two folders make_release
## wrote: the client's own plan, without a network.
##
## godot --headless --path . --script res://tools/measure_update.gd -- --old=DIR --new=DIR


func _init() -> void:
	var args: Dictionary = {}
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var kv := a.substr(2).split("=", true, 1)
			args[kv[0]] = kv[1] if kv.size() > 1 else "true"
	var old_dir := str(args.get("old", ""))
	var new_dir := str(args.get("new", ""))
	var old := JsonFile.read(old_dir.path_join("manifest.json"))
	var new := JsonFile.read(new_dir.path_join("manifest.json"))
	if old.is_empty() or new.is_empty():
		printerr("measure_update: --old and --new are folders with a manifest.json")
		quit(1)
		return
	for platform: String in new.platforms:
		var have: Array = old.platforms.get(platform, {}).get("files", [])
		var whole: Dictionary = {}
		var chunked: Array = []
		for file: Dictionary in have:
			whole[file.sha256] = true
			if file.has("chunks"):
				var table := JsonFile.read(old_dir.path_join(file.chunks))
				chunked.append({"path": old_dir.path_join(file.asset), "chunks": table.get("chunks", [])})
		var total := 0
		var download := 0
		for file: Dictionary in new.platforms[platform].files:
			total += int(file.size)
			if whole.has(file.sha256):
				continue
			if file.has("chunks"):
				var table := JsonFile.read(new_dir.path_join(file.chunks))
				download += Chunks.to_download(Chunks.plan(table, chunked))
			else:
				download += int(file.size)
		print("measure_update: %s %s -> %s: %.2f MB of %.2f MB" % [platform, old.version, new.version,
			download / 1048576.0, total / 1048576.0])
	quit()
