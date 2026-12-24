class_name InstallJob
extends RefCounted
## Puts the files of one release into a folder: the game of one version, or a new client. Runs in a thread of its own
## (start) or right away (run). The work goes into `staging`; only a complete and checked folder takes the place of
## `target`, so a job that is stopped, fails or dies leaves what was installed as it was, and the next one goes on
## from the bytes already there.
##
## A large file is put together from the chunks of installed versions that have not changed (Chunks) and the rest is
## downloaded. If that does not give the right file, it is downloaded whole.

const RECORD := "install.json"
const TABLES := ".tables"
## Free space left over after an install.
const SPARE := 64 * 1024 * 1024

## A release's manifest and the address it came from: asset names are beside it.
var manifest: Dictionary = {}
var manifest_url := ""
var platform := ""
var staging := ""
var target := ""
## Added to the record of what is installed (channel, date, notes...).
var extra: Dictionary = {}
## Installed folders to take unchanged chunks from: [{"dir", "record"}], the best first.
var sources: Array = []
## Read the chunks of the sources from disk instead of trusting their records: to repair a damaged install.
var repair := false
## Bytes free on the disk, -1 to ask it.
var free_space := -1
## Times a download that broke off is taken up again before giving up.
var retries := 4
var retry_delay := 0.5

var _http := Http.new()
var _mutex := Mutex.new()
var _state := {"phase": "planning", "error": "", "args": [], "file": "", "done": 0, "total": 0,
	"received": 0, "to_receive": 0, "reused": 0, "full": false}
var _stop := false
var _thread: Thread


func _init() -> void:
	_http.cancelled = func() -> bool: return _stop


func start() -> void:
	_thread = Thread.new()
	_thread.start(run)


## Stops the job; what it has got stays, and another job of the same release goes on from there.
func pause() -> void:
	_stop = true


## A copy of where the job stands: "phase" (planning, downloading, verifying, installing, done, failed, paused),
## "error" and "args" (when failed), "done"/"total" bytes of the files, "received"/"to_receive" bytes of the network.
func state() -> Dictionary:
	_mutex.lock()
	var out := _state.duplicate()
	_mutex.unlock()
	return out


func is_over() -> bool:
	return state().phase in ["done", "failed", "paused"]


## Waits for the thread. Call once is_over().
func finish() -> void:
	if _thread and _thread.is_started():
		_thread.wait_to_finish()


func run() -> Dictionary:
	var error := _install()
	_http.close()
	if error == "":
		_put({"phase": "done"})
	elif error == "cancelled" or _stop:
		_put({"phase": "paused"})
	else:
		var parts := error.split("|")
		_put({"phase": "failed", "error": parts[0], "args": Array(parts.slice(1))})
	return state()


## "" if this platform's part of the manifest can be installed.
func _check(section: Variant) -> String:
	if not section is Dictionary or not section.get("files") is Array or section.files.is_empty():
		return "ERR_NO_PLATFORM"
	for file: Variant in section.files:
		if not _is_file_entry(file):
			return "ERR_MANIFEST"
	return "" if Files.is_safe_relative(str(section.get("run", ""))) else "ERR_MANIFEST"


func _install() -> String:
	var section: Variant = manifest.get("platforms", {}).get(platform)
	var refused := _check(section)
	if refused != "":
		return refused
	var files: Array = section.files
	var total := 0
	for file: Dictionary in files:
		total += int(file.size)
	_put({"total": total})
	if DirAccess.make_dir_recursive_absolute(staging.path_join(TABLES)) != OK:
		return "ERR_WRITE|" + staging

	var found := _sources()
	var jobs: Array = []
	var records: Array = []
	var to_receive := 0
	var needed := 0
	var done := 0
	for file: Dictionary in files:
		var size := int(file.size)
		var record := {"path": file.path, "size": size, "sha256": file.sha256, "exec": bool(file.get("exec", false))}
		records.append(record)
		var table := {}
		if file.has("chunks"):
			var answer := _table(file)
			if answer.error != "":
				return answer.error
			table = answer.table
			record["chunks"] = table.chunks
		var final := staging.path_join(file.path)
		if Files.length(final) == size and Files.sha256(final, _http.cancelled) == file.sha256:
			done += size
			continue
		if _stop:
			return "cancelled"
		var ops := _plan(file, table, found)
		var part := final + ".part"
		var have := maxi(Files.length(part), 0)
		if have > size:
			DirAccess.remove_absolute(part)
			have = 0
		done += have
		needed += size - have
		to_receive += _left_to_download(ops, have)
		jobs.append({"file": file, "ops": ops, "table": table})
	_put({"done": done, "to_receive": to_receive, "reused": maxi(total - done - to_receive, 0)})

	var free := free_space
	if free < 0:
		var dir := DirAccess.open(staging)
		free = dir.get_space_left() if dir else 0
	# A file system that does not say (0) is not held against the player.
	if free > 0 and needed + SPARE > free:
		return "ERR_NO_SPACE|%d|%d" % [needed + SPARE, free]

	_put({"phase": "downloading"})
	for job: Dictionary in jobs:
		var error := _build(job.file, job.ops)
		if error != "":
			return error

	_put({"phase": "installing", "file": ""})
	return _put_in_place(section, records)


## The chunk table of a large file, from the release (kept in staging, so that a job taken up again has it).
func _table(file: Dictionary) -> Dictionary:
	var kept := staging.path_join(TABLES).path_join(str(file.sha256) + ".json")
	var table := JsonFile.read(kept)
	if Chunks.is_valid(table, int(file.size)) and table.sha256 == file.sha256:
		return {"table": table, "error": ""}
	var url := ClientConfig.resolve(str(file.chunks), manifest_url)
	var answer := _http.fetch(url)
	for attempt in retries:
		if answer.error not in ["interrupted", "offline"] or not _sleep(retry_delay * (attempt + 1)):
			break
		answer = _http.fetch(url)
	if answer.error != "":
		return {"table": {}, "error": _error_of(answer, url)}
	var data: Variant = JSON.parse_string(answer.body.get_string_from_utf8())
	if not data is Dictionary or not Chunks.is_valid(data, int(file.size)) or data.get("sha256") != file.sha256:
		return {"table": {}, "error": "ERR_MANIFEST"}
	JsonFile.write(kept, data)
	return {"table": data, "error": ""}


## What installed versions have: {"chunked": [{"path", "chunks", "name"}], "whole": {sha256: path}}.
func _sources() -> Dictionary:
	var chunked: Array = []
	var whole: Dictionary = {}
	for source: Dictionary in sources:
		var dir: String = source.dir
		for file: Variant in source.record.get("files", []):
			if not file is Dictionary or not Files.is_safe_relative(str(file.get("path", ""))):
				continue
			var path := dir.path_join(file.path)
			if Files.length(path) != int(file.get("size", -1)):
				continue
			var chunks: Variant = file.get("chunks")
			# A repair trusts no record: what each file has is read from the disk.
			if repair:
				var actual := Chunks.table(path)
				if actual.get("sha256") == file.get("sha256"):
					whole.get_or_add(str(file.sha256), path)
				chunks = actual.get("chunks")
			else:
				whole.get_or_add(str(file.get("sha256", "")), path)
			if chunks is Array:
				chunked.append({"path": path, "chunks": chunks, "name": file.path})
	return {"chunked": chunked, "whole": whole}


func _plan(file: Dictionary, table: Dictionary, found: Dictionary) -> Array:
	var size := int(file.size)
	if found.whole.has(file.sha256):
		return [{"at": 0, "length": size, "from": found.whole[file.sha256], "offset": 0}]
	if not table.is_empty():
		# The same file of another version first: its chunks lie in order, so they are copied in long runs.
		var same: Array = found.chunked.filter(func(s: Dictionary) -> bool: return s.name == file.path)
		var other: Array = found.chunked.filter(func(s: Dictionary) -> bool: return s.name != file.path)
		return Chunks.plan(table, same + other)
	return [{"at": 0, "length": size, "from": "", "offset": 0}]


func _left_to_download(ops: Array, have: int) -> int:
	var total := 0
	for op: Dictionary in ops:
		if op.from == "":
			total += maxi(op.at + op.length - maxi(op.at, have), 0)
	return total


## Makes staging/<path>, checked against its hash.
func _build(file: Dictionary, ops: Array) -> String:
	var final := staging.path_join(file.path)
	var part := final + ".part"
	DirAccess.make_dir_recursive_absolute(final.get_base_dir())
	_put({"file": str(file.path).get_file()})
	var whole := [{"at": 0, "length": int(file.size), "from": "", "offset": 0}]
	var downloaded_whole: bool = ops.size() == 1 and ops[0].from == ""
	for attempt in 3:
		var error := _assemble(file, ops, part)
		if error != "":
			return error
		_put({"phase": "verifying"})
		var sum := Files.sha256(part, _http.cancelled)
		if _stop:
			return "cancelled"
		_put({"phase": "downloading"})
		if sum == file.sha256:
			if DirAccess.rename_absolute(part, final) != OK:
				return "ERR_WRITE|" + final
			return ""
		DirAccess.remove_absolute(part)
		if downloaded_whole and attempt > 0:
			break
		# What was at hand does not fit, or the bytes came wrong: the whole file, from the release.
		ops = whole
		downloaded_whole = true
		var size := int(file.size)
		_mutex.lock()
		_state.done -= size
		_state.to_receive += size
		_state.full = true
		_mutex.unlock()
	return "ERR_DAMAGED|" + str(file.path).get_file()


## Writes `part` from where it ends to the file's length, as `ops` say.
func _assemble(file: Dictionary, ops: Array, part: String) -> String:
	var out := FileAccess.open(part, FileAccess.READ_WRITE if FileAccess.file_exists(part) else FileAccess.WRITE_READ)
	if out == null:
		return "ERR_WRITE|" + part
	out.seek_end()
	var url := ClientConfig.resolve(str(file.get("asset", "")), manifest_url)
	for op: Dictionary in ops:
		var at := out.get_position()
		var end: int = op.at + op.length
		if at >= end:
			continue
		var error := ""
		if op.from != "":
			error = _copy(out, op.from, op.offset + at - op.at, end - at)
			if error == "stale":
				# The installed file is not what its record says: these bytes come from the release.
				error = _download(out, url, end, int(file.size))
		else:
			error = _download(out, url, end, int(file.size))
		if error != "":
			out.close()
			return error
	out.close()
	return ""


func _copy(out: FileAccess, from: String, offset: int, length: int) -> String:
	var f := FileAccess.open(from, FileAccess.READ)
	if f == null or f.get_length() < offset + length:
		return "stale"
	f.seek(offset)
	var left := length
	while left > 0:
		if _stop:
			return "cancelled"
		var data := f.get_buffer(mini(left, 1 << 20))
		if data.is_empty():
			return "stale"
		if not out.store_buffer(data):
			return "ERR_DISK_FULL"
		left -= data.size()
		_count({"done": data.size()})
	return ""


## Downloads from where `out` stands to `end`, taking it up again when it breaks off.
func _download(out: FileAccess, url: String, end: int, size: int) -> String:
	var attempts := 0
	while out.get_position() < end:
		var before := out.get_position()
		var sink := func(data: PackedByteArray) -> bool:
			# A server must not be able to grow the file past what the manifest says.
			data = data.slice(0, maxi(end - out.get_position(), 0))
			if data.is_empty():
				return true
			if not out.store_buffer(data):
				return false
			_count({"done": data.size(), "received": data.size()})
			return true
		var answer := _http.fetch(url, {"from": before, "to": end if end < size else -1, "sink": sink})
		if _stop:
			return "cancelled"
		if answer.error == "" and out.get_position() >= end:
			return ""
		if answer.error == "write":
			return "ERR_DISK_FULL"
		if answer.error == "refused":
			return _error_of(answer, url)
		if answer.error == "http" and int(answer.status) < 500:
			return _error_of(answer, url)
		attempts = 1 if out.get_position() > before else attempts + 1
		if attempts > retries:
			return _error_of(answer, url) if answer.error != "" else "ERR_INTERRUPTED"
		out.flush()
		if not _sleep(retry_delay * attempts):
			return "cancelled"
	return ""


static func _error_of(answer: Dictionary, url: String) -> String:
	match answer.error:
		"offline":
			return "ERR_OFFLINE"
		"interrupted":
			return "ERR_INTERRUPTED"
		"refused":
			return "ERR_ADDRESS"
		"cancelled":
			return "cancelled"
		"write":
			return "ERR_DISK_FULL"
	if int(answer.status) == 404:
		return "ERR_NOT_FOUND|" + url.get_file()
	return "ERR_HTTP|%d" % int(answer.status)


func _put_in_place(section: Dictionary, records: Array) -> String:
	var record := extra.duplicate()
	record.merge({"version": str(manifest.get("version", "")), "mod_api": str(manifest.get("mod_api", "")),
		"core_version": str(manifest.get("core_version", "")), "platform": platform, "run": str(section.run),
		"files": records}, true)
	record["installed"] = int(Time.get_unix_time_from_system())
	if not Files.is_safe_relative(record.run) or not records.any(func(f: Dictionary) -> bool: return f.path == record.run):
		return "ERR_MANIFEST"
	# Each was checked when it was made; they are looked for once more, so that nothing that took one meanwhile can
	# put an incomplete folder where a whole one is.
	for file: Dictionary in records:
		if Files.length(staging.path_join(file.path)) != int(file.size):
			return "ERR_STAGING|" + str(file.path).get_file()
	if JsonFile.write(staging.path_join(RECORD), record) != OK:
		return "ERR_WRITE|" + staging
	for file: Dictionary in records:
		if file.exec and platform != "windows" and OS.get_name() != "Windows":
			FileAccess.set_unix_permissions(staging.path_join(file.path),
				FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER | FileAccess.UNIX_EXECUTE_OWNER
				| FileAccess.UNIX_READ_GROUP | FileAccess.UNIX_EXECUTE_GROUP
				| FileAccess.UNIX_READ_OTHER | FileAccess.UNIX_EXECUTE_OTHER)
	Files.remove(staging.path_join(TABLES))
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	var old := target + ".old"
	Files.remove(old)
	if DirAccess.dir_exists_absolute(target) and DirAccess.rename_absolute(target, old) != OK:
		return "ERR_IN_USE"
	if DirAccess.rename_absolute(staging, target) != OK:
		DirAccess.rename_absolute(old, target)
		return "ERR_WRITE|" + target
	Files.remove(old)
	return ""


static func _is_file_entry(file: Variant) -> bool:
	return file is Dictionary and Files.is_safe_relative(str(file.get("path", ""))) \
		and str(file.get("path", "")) != RECORD and str(file.get("asset", "")) != "" \
		and str(file.get("sha256", "")).length() == 64 and int(file.get("size", -1)) >= 0


## False if the job was stopped meanwhile.
func _sleep(seconds: float) -> bool:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		if _stop:
			return false
		OS.delay_msec(20)
	return true


func _put(values: Dictionary) -> void:
	_mutex.lock()
	_state.merge(values, true)
	_mutex.unlock()


func _count(values: Dictionary) -> void:
	_mutex.lock()
	for key: String in values:
		_state[key] += values[key]
	_mutex.unlock()
