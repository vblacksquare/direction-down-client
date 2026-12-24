class_name Files
## Folders and files of the client's data.


static func size_of(dir: String) -> int:
	var total := 0
	var d := DirAccess.open(dir)
	if d == null:
		return 0
	d.include_hidden = true
	for file in d.get_files():
		var f := FileAccess.open(dir.path_join(file), FileAccess.READ)
		if f:
			total += f.get_length()
	for sub in d.get_directories():
		total += size_of(dir.path_join(sub))
	return total


## Removes a folder and all in it. Never follows a link out of it.
static func remove(dir: String) -> Error:
	var d := DirAccess.open(dir)
	if d == null:
		return OK
	d.include_hidden = true
	for file in d.get_files():
		var err := d.remove(file)
		if err != OK:
			return err
	for sub in d.get_directories():
		var err := OK if not d.is_link(sub) else d.remove(sub)
		if not d.is_link(sub):
			err = remove(dir.path_join(sub))
		if err != OK:
			return err
	return DirAccess.remove_absolute(dir)


static func sha256(path: String, stop: Callable = Callable()) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	while f.get_position() < f.get_length():
		if stop.is_valid() and stop.call():
			return ""
		hash.update(f.get_buffer(1 << 20))
	return hash.finish().hex_encode()


static func length(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	return -1 if f == null else f.get_length()


## A path of a manifest that stays inside the folder it is put in.
static func is_safe_relative(path: String) -> bool:
	if path == "" or path.is_absolute_path() or path.begins_with("/") or "\\" in path or ":" in path:
		return false
	for part in path.split("/"):
		if part == "" or part == "." or part == "..":
			return false
	return true
