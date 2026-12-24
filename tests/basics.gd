extends "res://tests/lib/case.gd"
## The pieces on their own: versions in order, safe paths, web addresses, and chunk tables of real packs.


func run() -> void:
	for folder: String in ["res://src", "res://tools", "res://tests", "res://shared"]:
		for path in _scripts(folder):
			var script := load(path) as GDScript
			check(script != null and script.can_instantiate(), "compiles: " + path)

	for pair: Array in [["1.0.0", "1.0.1"], ["0.9.0", "0.10.0"], ["1.0.0-test2", "1.0.0-test10"],
			["1.0.0-test1", "1.0.0"], ["1.0.0", "1.1.0-test1"]]:
		eq(VersionOrder.compare(pair[0], pair[1]), -1, "%s is older than %s" % pair)
		eq(VersionOrder.compare(pair[1], pair[0]), 1, "%s is newer than %s" % [pair[1], pair[0]])
	eq(VersionOrder.compare("v1.2", "1.2.0"), 0, "a leading v and a missing number")

	for bad: String in ["", "/a", "../a", "a/../b", "a//b", "C:/a", "a\\b", "res://a"]:
		check(not Files.is_safe_relative(bad), "unsafe path refused: " + bad)
	check(Files.is_safe_relative("Direction Down.app/Contents/MacOS/Direction Down"), "a path of a Mac bundle")

	var parts := Http.split("https://github.com/a/b?c=1")
	eq([parts.host, parts.port, parts.tls, parts.path], ["github.com", 443, true, "/a/b?c=1"], "an address")
	eq(Http.split("http://127.0.0.1:28200").port, 28200, "a port")
	eq(Http.split("file:///etc/passwd"), {}, "only the web")

	# Two versions of a pack: the unchanged files are chunks of the old one wherever they moved.
	var old := work.path_join("old.pck")
	var new := work.path_join("new.pck")
	make_pck(old, game_files(1))
	var changed := game_files(2)
	changed["res://data/0_first.bin"] = noise(100000, 77)  # shifts everything after it
	make_pck(new, changed)
	var before := Chunks.table(old)
	var after := Chunks.table(new)
	check(Chunks.is_valid(after, Files.length(new)), "the table covers the file")
	eq(after.sha256, Files.sha256(new), "the table's hash is the file's")
	var ops := Chunks.plan(after, [{"path": old, "chunks": before.chunks}])
	var at := 0
	for op: Dictionary in ops:
		eq(op.at, at, "the plan covers the file in order")
		at += op.length
	eq(at, int(after.size), "the plan ends at the end")
	var download := Chunks.to_download(ops)
	print("chunks: %d of %d bytes to download, %d steps" % [download, after.size, ops.size()])
	# 3 changed files of 64 KiB, the new ones, the file table.
	check(download < 450000 and download > 3 * 65536, "only what changed is downloaded: %d" % download)
	var whole := Chunks.plan(after, [])
	eq(Chunks.to_download(whole), int(after.size), "with nothing at hand it is all downloaded")
	eq(whole.size(), 1, "in one piece")

	# The same packs inside a program, as the game's own exports of Windows and Linux carry them.
	var program := noise(3 << 20, 11)
	var old_exe := work.path_join("old.exe")
	var new_exe := work.path_join("new.exe")
	_embed(old_exe, program, old)
	_embed(new_exe, program, new)
	eq(PckReader.embedded_start(new_exe), program.size(), "the pack inside is found")
	eq(PckReader.embedded_start(new), 0, "a pack on its own has none inside")
	eq(PckReader.open(new_exe, program.size()).files.size(), PckReader.open(new).files.size(), "and is read")
	var exe := Chunks.plan(Chunks.table(new_exe), [{"path": old_exe, "chunks": Chunks.table(old_exe).chunks}])
	print("chunks of a program: %d of %d bytes to download" % [Chunks.to_download(exe), Files.length(new_exe)])
	check(Chunks.to_download(exe) < download + 4096, "an embedded pack updates like a pack on its own")

	_languages()


## The client opens in the language the game is played in, until one is chosen in the client itself.
func _languages() -> void:
	eq(Saves.game_language(), "", "no game yet, no language of its own")
	var path := Saves.game_dir().path_join("settings.cfg")
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "version", 2)
	cfg.set_value("screen", "language", "")
	cfg.save(path)
	eq(Saves.game_language(), "ru", "settings of a game that spoke Russian only")
	eq([Lang.choose(""), Lang.choose("en")], ["ru", "en"], "the game's language, but for one chosen in the client")
	cfg.set_value("meta", "version", 3)
	cfg.save(path)
	eq(Saves.game_language(), "", "later settings may leave it to the system")
	cfg.set_value("screen", "language", "en")
	cfg.save(path)
	eq(Lang.choose(""), "en", "... or name one")
	DirAccess.remove_absolute(path)


## A program with a pack at its end, laid out as Godot's "embed_pck" does: the pack, its size, "GDPC".
func _embed(path: String, program: PackedByteArray, pack: String) -> void:
	var data := FileAccess.get_file_as_bytes(pack)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(program)
	f.store_buffer(data)
	f.store_64(data.size())
	f.store_32(PckReader.MAGIC)


func _scripts(folder: String) -> Array:
	var out: Array = []
	var dir := DirAccess.open(folder)
	if dir == null:
		return out
	for file in dir.get_files():
		if file.get_extension() == "gd":
			out.append(folder.path_join(file))
	for sub in dir.get_directories():
		out.append_array(_scripts(folder.path_join(sub)))
	return out
