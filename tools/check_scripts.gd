extends SceneTree
## Loads every script of the client and fails if one does not compile: Godot's import says so and still exits with 0.
## godot --headless --path . --script res://tools/check_scripts.gd   (tools/test.sh and tools/sync.sh run it)

const FOLDERS := ["res://src", "res://shared", "res://tools", "res://tests"]


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	await process_frame
	var bad := PackedStringArray()
	for folder: String in FOLDERS:
		_walk(folder, bad)
	if bad.is_empty():
		print("check_scripts: ok")
		quit(0)
	else:
		print("check_scripts: do not compile: " + ", ".join(bad))
		quit(1)


func _walk(folder: String, bad: PackedStringArray) -> void:
	for sub in DirAccess.get_directories_at(folder):
		_walk(folder.path_join(sub), bad)
	for file in DirAccess.get_files_at(folder):
		if file.get_extension() == "gd":
			var script := load(folder.path_join(file)) as GDScript
			if script == null or not script.can_instantiate():
				bad.append(folder.path_join(file))
