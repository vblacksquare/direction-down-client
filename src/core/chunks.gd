class_name Chunks
## Updating a large file by parts. A release carries, for each large file, a table of its chunks in order: length and
## hash. A .pck, also one embedded in the program, is cut along its own file table, so a file of the game that did not
## change is one chunk that stays the same wherever it moved; everything else is cut into blocks. The new file is then put together from the chunks of an
## installed version that match and the parts of the release's file that do not (asked for with Range).
##
## The release script (tools/make_release.gd) and the client both use this, so they always agree on the format.

const FORMAT := 1
const BLOCK := 1 << 20
## Hex digits of the chunk hashes kept: enough to tell chunks apart; the hash of the whole file checks the result.
const HASH_LENGTH := 20
## Matching chunks smaller than this between two parts to download are downloaded along with them: one request less.
const GAP := 1 << 16


## {"format", "size", "sha256", "chunks": [[length, hash], ...]}, {} if the file cannot be read.
static func table(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var size := f.get_length()
	var whole := HashingContext.new()
	whole.start(HashingContext.HASH_SHA256)
	var chunks: Array = []
	var at := 0
	for end: int in _cuts(path, size):
		var data := f.get_buffer(end - at)
		if data.is_empty():
			continue
		whole.update(data)
		var part := HashingContext.new()
		part.start(HashingContext.HASH_SHA256)
		part.update(data)
		chunks.append([data.size(), part.finish().hex_encode().left(HASH_LENGTH)])
		at = end
	return {"format": FORMAT, "size": size, "sha256": whole.finish().hex_encode(), "chunks": chunks}


## Whether `data` is a table of a file of `size` bytes.
static func is_valid(data: Dictionary, size: int) -> bool:
	if int(data.get("format", 0)) != FORMAT or not data.get("chunks") is Array or int(data.get("size", -1)) != size:
		return false
	var total := 0
	for chunk: Variant in data.chunks:
		if not chunk is Array or chunk.size() != 2 or int(chunk[0]) <= 0:
			return false
		total += int(chunk[0])
	return total == size


## How to make the file `wanted` describes: [{"at", "length", "from" (a local file, "" to download), "offset"}] in
## order, covering it all. sources: [{"path", "chunks"}] of files at hand.
static func plan(wanted: Dictionary, sources: Array) -> Array:
	var have: Dictionary = {}
	for source: Dictionary in sources:
		var offset := 0
		for chunk: Array in source.chunks:
			var length := int(chunk[0])
			have.get_or_add("%d:%s" % [length, chunk[1]], [source.path, offset])
			offset += length
	var ops: Array = []
	var at := 0
	for chunk: Array in wanted.chunks:
		var length := int(chunk[0])
		var found: Array = have.get("%d:%s" % [length, chunk[1]], ["", at])
		_join(ops, {"at": at, "length": length, "from": found[0], "offset": int(found[1])})
		at += length
	var out: Array = []
	for i in ops.size():
		var op: Dictionary = ops[i]
		if op.from != "" and op.length < GAP and not out.is_empty() and out[-1].from == "" \
				and i + 1 < ops.size() and ops[i + 1].from == "":
			op = {"at": op.at, "length": op.length, "from": "", "offset": op.at}
		_join(out, op)
	return out


static func to_download(ops: Array) -> int:
	var total := 0
	for op: Dictionary in ops:
		if op.from == "":
			total += op.length
	return total


static func _join(ops: Array, op: Dictionary) -> void:
	if not ops.is_empty():
		var last: Dictionary = ops[-1]
		if last.from == op.from and last.offset + last.length == op.offset:
			last.length += op.length
			return
	ops.append(op)


## Where the chunks end, rising, the last one at `size`.
static func _cuts(path: String, size: int) -> Array:
	var marks: Dictionary = {size: true}
	var start := PckReader.embedded_start(path)
	var pack := PckReader.open(path, start)
	if pack:
		marks[start] = true
		for name: String in pack.files:
			var from: int = pack.files[name][0]
			marks[clampi(from, 0, size)] = true
			marks[clampi(from + int(pack.files[name][1]), 0, size)] = true
	var sorted := marks.keys()
	sorted.sort()
	var out: Array = []
	var at := 0
	for mark: int in sorted:
		while mark - at > BLOCK:
			at += BLOCK
			out.append(at)
		if mark > at:
			out.append(mark)
			at = mark
	return out
