extends Node
## What a test of the client uses: checks, and releases made into the folder of the mock GitHub (--mock-root). A test
## is tests/<name>.gd, extends this and fills in run(); tools/test.sh starts the mock and runs it.

var failures := 0
var mock := ""
var work := ""
var root: Window


## Called by run.gd; the number of failed checks.
func start() -> int:
	root = get_tree().root
	var net := root.get_node("Net")
	ClientConfig.load_all(net.args)
	mock = str(net.args.get("mock-root", ""))
	work = str(net.args.get("work", ""))
	Prefs.load_file()
	root.get_node("Mods").dir = ClientConfig.mods_dir()
	root.get_node("Mods").cfg_path = ClientConfig.mods_cfg()
	await run()
	if failures == 0:
		print("all checks passed")
	return failures


func run() -> void:
	pass


func pause_for(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func check(condition: bool, what: String) -> bool:
	if not condition:
		failures += 1
		print("FAILED: " + what)
	return condition


func eq(got: Variant, wanted: Variant, what: String) -> bool:
	return check(typeof(got) == typeof(wanted) and got == wanted, "%s: got %s, wanted %s" % [what, got, wanted])


## Waits until `condition` is true, at most `seconds`.
func until(condition: Callable, seconds: float, what: String) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not condition.call():
		if Time.get_ticks_msec() > end:
			check(false, "timed out: " + what)
			return false
		await get_tree().process_frame
	return true


static func write(path: String, data: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(data)


static func write_text(path: String, text: String) -> void:
	write(path, text.to_utf8_buffer())


## Bytes that are always the same for the same seed and never compress into a short pattern.
static func noise(size: int, seed_value: int) -> PackedByteArray:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var out := PackedByteArray()
	out.resize(size)
	for i in range(0, size - 3, 4):
		out.encode_u32(i, rng.randi())
	return out


## A real .pck of these files: res path -> bytes.
func make_pck(path: String, files: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var staging := work.path_join("pck-%d" % Time.get_ticks_usec())
	var packer := PCKPacker.new()
	packer.pck_start(path)
	var i := 0
	for name: String in files:
		var source := staging.path_join(str(i))
		write(source, files[name])
		packer.add_file(name, source)
		i += 1
	packer.flush()
	Files.remove(staging)


## The files of a game version: 40 files of 64 KiB, of which `changed` of them differ by version, and a new one.
static func game_files(revision: int, changed: int = 3) -> Dictionary:
	var out := {}
	for i in 40:
		out["res://data/file_%02d.bin" % i] = noise(65536, i + (1000 * revision if i < changed else 0))
	out["res://data/new_in_%d.bin" % revision] = noise(3000, 5000 + revision)
	return out


## A fake export of the game in `dir`, for --platform=linux: a shell script as the program and a real .pck.
## The script writes its arguments to <work>/launched.txt and quits with what <work>/exit_code.txt says.
func make_export(dir: String, revision: int, script_tail: String = "") -> void:
	var script := "#!/bin/sh\n# revision %d\nfor a in \"$@\"; do echo \"$a\"; done > '%s/launched.txt'\n%s\n" % [revision,
		work, script_tail]
	script += "exit $(cat '%s/exit_code.txt' 2>/dev/null || echo 0)\n" % work
	write_text(dir.path_join("direction-down.x86_64"), script)
	make_pck(dir.path_join("direction-down.pck"), game_files(revision))


## Publishes a version on the mock GitHub and puts it into the index.
func publish(version: String, revision: int, options: Dictionary = {}) -> void:
	var export_dir := work.path_join("exports/" + version)
	make_export(export_dir, revision, str(options.get("script_tail", "")))
	var client: bool = options.get("client", false)
	var tag := ("client-v" if client else "v") + version
	var notes := work.path_join("notes.txt")
	write_text(notes, str(options.get("notes", "Notes of " + version)))
	var args := {"version": version, "linux": export_dir, "out": repo_dir().path_join(tag), "tag": tag,
		"notes": notes, "mod-api": str(options.get("mod_api", "1.20")), "core-version": "0.1.0",
		"date": str(options.get("date", "2026-12-%02d" % (revision + 1)))}
	if options.get("index", true):
		args["index"] = repo_dir().path_join("index")
	if options.has("channel"):
		args["channel"] = options.channel
	if client:
		args["client"] = "true"
	var error := ReleaseBuilder.build(args)
	check(error == "", "release %s builds: %s" % [version, error])


func repo_dir() -> String:
	return mock.path_join(ClientConfig.repo)


func set_faults(faults: Dictionary) -> void:
	write_text(mock.path_join("_faults.json"), JSON.stringify(faults))


## The requests the mock has had: [{"path", "range", "status", "sent"}].
func requests(part: String = "") -> Array:
	var out: Array = []
	for line in FileAccess.get_file_as_string(mock.path_join("_log.jsonl")).split("\n", false):
		var entry: Variant = JSON.parse_string(line)
		if entry is Dictionary and (part == "" or part in entry.path):
			out.append(entry)
	return out


func clear_requests() -> void:
	DirAccess.remove_absolute(mock.path_join("_log.jsonl"))
