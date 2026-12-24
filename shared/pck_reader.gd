class_name PckReader
extends RefCounted
## Reads the file table of a .pck without mounting it (Godot cannot unmount a pack).
## Used to read mod.json, to find mods that replace the same file and to check downloads.

const MAGIC := 0x43504447  # "GDPC"
const DIR_ENCRYPTED := 1
const FILE_REMOVAL := 2

var path := ""
## "res://..." -> [absolute offset, size]
var files: Dictionary = {}


## Returns null if the file is not a readable pack. `start`: where the pack begins, for one embedded in a program
## (embedded_start); its offsets count from there.
static func open(p_path: String, start: int = 0) -> PckReader:
	var f := FileAccess.open(p_path, FileAccess.READ)
	if f == null or f.get_length() < start + 100:
		return null
	f.seek(start)
	if f.get_32() != MAGIC:
		return null
	var format := f.get_32()
	if format < 2 or format > 4:
		return null
	f.seek(f.get_position() + 12)  # engine version
	var flags := f.get_32()
	if flags & DIR_ENCRYPTED:
		return null
	var base := f.get_64() + start
	if format >= 3:
		f.seek(start + f.get_64())  # file table offset
	else:
		f.seek(f.get_position() + 64)  # reserved
	var reader := PckReader.new()
	reader.path = p_path
	for i in f.get_32():
		var name_size := f.get_32()
		if f.eof_reached() or name_size > 4096:
			return null
		var file_path := f.get_buffer(name_size).get_string_from_utf8()
		var offset := f.get_64()
		var size := f.get_64()
		f.seek(f.get_position() + 16)  # md5
		if f.get_32() & FILE_REMOVAL:
			continue
		if not file_path.begins_with("res://"):
			file_path = "res://" + file_path
		reader.files[file_path] = [base + offset, size]
	return reader


## Where the pack embedded at the end of a program begins (the export's "embed_pck": pack, its size, the magic), 0 if
## there is none.
static func embedded_start(p_path: String) -> int:
	var f := FileAccess.open(p_path, FileAccess.READ)
	if f == null or f.get_length() < 112:
		return 0
	var end := f.get_length()
	f.seek(end - 4)
	if f.get_32() != MAGIC:
		return 0
	f.seek(end - 12)
	var start := end - 12 - f.get_64()
	return start if start > 0 else 0


func read_text(file_path: String) -> String:
	if not files.has(file_path):
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	f.seek(files[file_path][0])
	return f.get_buffer(files[file_path][1]).get_string_from_utf8()


## The bytes of a file in the pack, empty if it is not there or larger than `most`.
func read_bytes(file_path: String, most: int) -> PackedByteArray:
	if not files.has(file_path) or files[file_path][1] > most:
		return PackedByteArray()
	var f := FileAccess.open(path, FileAccess.READ)
	f.seek(files[file_path][0])
	return f.get_buffer(files[file_path][1])


## Parsed res://mods/<id>/mod.json, or null.
func mod_info(id: String) -> ModInfo:
	var json_path := "res://mods/%s/mod.json" % id
	if not files.has(json_path):
		return null
	return ModInfo.from_json(read_text(json_path), json_path)


## Files whose replacement matters to other mods (what the export and tools/pack_mod.gd add for the engine does not).
func content_paths() -> Array:
	return files.keys().filter(func(p: String) -> bool:
		return not p.begins_with("res://.godot/") and p != "res://project.binary" \
			and p.get_extension() != "remap")
