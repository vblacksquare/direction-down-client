extends Node
## The command line, under the name the shared mod code knows (the game's Net). --key=value or --flag.

var args: Dictionary = {}


func _init() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var kv := a.substr(2).split("=", true, 1)
			args[kv[0]] = kv[1] if kv.size() > 1 else "true"


func arg(key: String, default: String = "") -> String:
	return args.get(key, default)


func has_arg(key: String) -> bool:
	return args.has(key)
