extends Node
## The shared look announces itself to mods here ("ui.theme"); the client runs no mods.


func emit(_event: String, context: Dictionary = {}) -> Dictionary:
	return context


func has_handlers(_event: String) -> bool:
	return false
