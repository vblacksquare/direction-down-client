class_name Library
## The versions installed side by side, each in its own folder of versions/ with a record of its files.


## The records, newest first; each with "dir" added.
static func installed() -> Array:
	var out: Array = []
	var root := ClientConfig.versions_dir()
	var dir := DirAccess.open(root)
	if dir == null:
		return out
	for name in dir.get_directories():
		if name.ends_with(".old") or name.ends_with(".gone"):
			continue
		var record := read(root.path_join(name))
		if not record.is_empty():
			out.append(record)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return VersionOrder.newer(a.version, b.version))
	return out


## The record of the install in `dir`, {} if there is none or files of it are missing or cut short.
static func read(dir: String) -> Dictionary:
	var record := JsonFile.read(dir.path_join(InstallJob.RECORD))
	if not record.get("files") is Array or str(record.get("version", "")) == "":
		return {}
	record["dir"] = dir
	return record


static func get_version(version: String) -> Dictionary:
	return read(folder(version))


static func folder(version: String) -> String:
	return ClientConfig.versions_dir().path_join(version)


## "" if every file is there with its size, else the first that is not.
static func missing_file(record: Dictionary) -> String:
	for file: Variant in record.files:
		if Files.length(str(record.dir).path_join(str(file.path))) != int(file.size):
			return str(file.path)
	return ""


static func size_of(version: String) -> int:
	return Files.size_of(folder(version))


static func remove(version: String) -> String:
	var dir := folder(version)
	# Renamed first: a half-removed folder must not pass for an install. Renaming also fails on Windows while the
	# game of this folder runs.
	var gone := dir + ".gone"
	Files.remove(gone)
	if DirAccess.rename_absolute(dir, gone) != OK:
		return "ERR_IN_USE"
	if Files.remove(gone) != OK:
		return "ERR_IN_USE"
	Files.remove(staging(version))
	return ""


## Ends what a crash or a power cut stopped, at the client's start. A swap stopped between its two renames leaves
## only `<version>.old`: it goes back. A `<version>.gone` is a removal that did not finish.
static func recover() -> void:
	for root: String in [ClientConfig.versions_dir(), ClientConfig.client_dir()]:
		var dir := DirAccess.open(root)
		if dir == null:
			continue
		for name in dir.get_directories():
			var path := root.path_join(name)
			if name.ends_with(".gone"):
				Files.remove(path)
			elif name.ends_with(".old"):
				var kept := path.trim_suffix(".old")
				if DirAccess.dir_exists_absolute(kept):
					Files.remove(path)
				else:
					DirAccess.rename_absolute(path, kept)


static func staging(version: String) -> String:
	return ClientConfig.downloads_dir().path_join(version)


## Whether a download of `version` waits to be taken up.
static func has_part(version: String) -> bool:
	return DirAccess.dir_exists_absolute(staging(version))


static func executable(record: Dictionary) -> String:
	return str(record.dir).path_join(str(record.run))


## What a job for `entry` (of the index) needs. `manifest`: the release's, fetched with fetch_manifest.
static func job(entry: Dictionary, manifest: Dictionary, repair: bool = false) -> InstallJob:
	var out := InstallJob.new()
	out.manifest = manifest
	out.manifest_url = entry.manifest
	out.platform = ClientConfig.platform
	out.staging = staging(entry.version)
	out.target = folder(entry.version)
	out.extra = {"channel": entry.channel, "date": entry.date, "title": entry.title, "notes": entry.notes}
	out.repair = repair
	out.sources = sources_for(entry.version)
	return out


## Installed versions to take unchanged chunks from: those nearest to `version` first.
static func sources_for(version: String) -> Array:
	var older: Array = []
	var newer: Array = []
	for record: Dictionary in installed():
		if record.platform != ClientConfig.platform:
			continue
		var item := {"dir": record.dir, "record": record}
		if VersionOrder.compare(record.version, version) <= 0:
			older.append(item)
		else:
			newer.push_front(item)
	return older + newer


## The manifest of an entry: {"manifest": {}, "error": ""}. Kept, so that an install can be taken up with no index.
static func fetch_manifest(entry: Dictionary, http: Http) -> Dictionary:
	var answer := http.fetch(entry.manifest)
	var kept := ClientConfig.cache_dir().path_join("manifest-%s.json" % entry.version)
	if answer.error != "":
		var cached := JsonFile.read(kept)
		if answer.error in ["offline", "interrupted"] and not cached.is_empty():
			return {"manifest": cached, "error": ""}
		return {"manifest": {}, "error": ReleaseIndex.error_of(answer)}
	var data: Variant = JSON.parse_string(answer.body.get_string_from_utf8())
	if not data is Dictionary or int(data.get("format", 0)) != 1 or str(data.get("version", "")) != entry.version \
			or not data.get("platforms") is Dictionary:
		return {"manifest": {}, "error": "ERR_MANIFEST"}
	JsonFile.write(kept, data)
	return {"manifest": data, "error": ""}


## How many bytes an install of `manifest` would download now: {"download", "size", "from" (the version its unchanged
## chunks come from, "")}. Without the chunk tables it cannot tell, and says the whole size.
static func estimate(job_for: InstallJob) -> Dictionary:
	var section: Dictionary = job_for.manifest.get("platforms", {}).get(job_for.platform, {})
	var size := 0
	for file: Variant in section.get("files", []):
		size += int(file.size)
	return {"size": size, "from": "" if job_for.sources.is_empty() else str(job_for.sources[0].record.version)}
