class_name ModDownloader
extends Node
## Downloads <id>.pck from GitHub Releases into the mods folder.
## --mods-api=URL replaces the GitHub API address (tests, mirrors).

signal progress(text: String)

const GITHUB_API := "https://api.github.com"
const HEADERS := ["User-Agent: DirectionDown", "Accept: application/vnd.github+json"]


## entries: {"id", "repo": "owner/repo@tag", "version"}. Returns error lines, empty on success.
## Nothing is installed unless every mod downloaded and passed the check.
func download(entries: Array) -> PackedStringArray:
	var errors := PackedStringArray()
	var dir := Mods.external_dir()
	DirAccess.make_dir_recursive_absolute(dir)
	var ready_ids: Array = []
	for entry: Dictionary in entries:
		var id: String = entry.id
		progress.emit(tr("JOIN_MODS_PROGRESS") % id)
		var error: String = await _fetch(entry, dir.path_join(id + ".pck.part"))
		if error == "":
			ready_ids.append(id)
		else:
			errors.append(error)
	for id: String in ready_ids:
		var part := dir.path_join(id + ".pck.part")
		if errors.is_empty():
			var err := DirAccess.rename_absolute(part, dir.path_join(id + ".pck"))
			if err != OK:
				errors.append(tr("MODS_ERROR_HTTP") % [id, error_string(err)])
			else:
				for entry: Dictionary in entries:
					if entry.id == id:
						ModLibrary.remember_source(id, entry.repo)
		else:
			DirAccess.remove_absolute(part)
	return errors


## "owner/repo", "owner/repo@tag" or the address of the repository on GitHub -> the first two, "" for anything else.
static func repo_of(text: String) -> String:
	var out := text.strip_edges().trim_suffix("/").trim_suffix(".git")
	for prefix: String in ["https://", "http://", "www.", "github.com/"]:
		out = out.trim_prefix(prefix)
	var full := out if "@" in out else out + "@latest"
	if RegEx.create_from_string(Modpack.REPO_PATTERN).search(full) == null or out.get_slice("@", 0).count("/") != 1:
		return ""
	return out


## The release of "owner/repo" (its latest) or "owner/repo@tag": {"tag", "packs": {mod id: address}, "error"}.
func release(repo: String) -> Dictionary:
	var name := repo.get_slice("@", 0)
	var tag := repo.get_slice("@", 1) if "@" in repo else ""
	var url := "%s/repos/%s/releases/%s" % [Net.arg("mods-api", GITHUB_API), name,
		"latest" if tag == "" else "tags/" + tag.uri_encode()]
	var answer := await _request(url, "")
	if answer.error != "":
		return {"tag": "", "packs": {}, "error": tr("MODS_ERROR_HTTP") % [repo, answer.error]}
	var data: Variant = JSON.parse_string(answer.body.get_string_from_utf8())
	var found: Dictionary = {}
	var id_pattern := RegEx.create_from_string(Modpack.ID_PATTERN)
	if data is Dictionary and data.get("assets") is Array:
		for asset: Variant in data.assets:
			# The id becomes a file name.
			if asset is Dictionary and str(asset.get("name", "")).ends_with(".pck") \
					and id_pattern.search(str(asset.name).trim_suffix(".pck")):
				found[str(asset.name).trim_suffix(".pck")] = str(asset.get("browser_download_url", ""))
	if found.is_empty():
		return {"tag": "", "packs": {}, "error": tr("MODS_ERROR_NO_PACK") % repo}
	return {"tag": str(data.get("tag_name", tag)), "packs": found, "error": ""}


## Installs the mods of a release (install by name, and updates): {"installed": [ModInfo], "errors": [lines]}.
## Nothing is installed unless every pack downloaded and passed the check. A mod that is loaded now takes its new
## pack at the next start.
func install(repo: String) -> Dictionary:
	var found := await release(repo)
	if found.error != "":
		return {"installed": [], "errors": [found.error]}
	var dir := Mods.external_dir()
	DirAccess.make_dir_recursive_absolute(dir)
	var errors: Array = []
	var ready: Array = []  # [ModInfo, part, PckReader]
	for id: String in found.packs:
		progress.emit(tr("JOIN_MODS_PROGRESS") % id)
		var installed := Mods.find(id)
		if id == Mods.CORE_ID or (installed and installed.builtin):
			errors.append(tr("MODS_ERROR_BUILTIN") % id)
			continue
		var part := dir.path_join(id + ".pck.part")
		var file := await _request(found.packs[id], part)
		var reader: PckReader = PckReader.open(part) if file.error == "" else null
		var info := reader.mod_info(id) if reader else null
		if file.error != "":
			errors.append(tr("MODS_ERROR_HTTP") % [repo, file.error])
		elif info == null:
			errors.append(tr("MODS_ERROR_NOT_A_MOD") % [id, repo])
		elif not ModRequirements.api_problem(info).is_empty():
			var reason := ModRequirements.api_problem(info)
			errors.append("%s: %s" % [id, tr(reason[0]) % reason.slice(1)])
		else:
			ready.append([info, part, reader])
			continue
		DirAccess.remove_absolute(part)
	var done: Array = []
	for row: Array in ready:
		var info: ModInfo = row[0]
		var part: String = row[1]
		if not errors.is_empty():
			DirAccess.remove_absolute(part)
			continue
		var target := dir.path_join(info.id + ".pck")
		var loaded := Mods.is_loaded(info.id)
		var err := DirAccess.rename_absolute(part, target + ".new" if loaded else target)
		if err != OK:
			errors.append(tr("MODS_ERROR_HTTP") % [info.id, error_string(err)])
			continue
		ModLibrary.remember_source(info.id, "%s@%s" % [repo.get_slice("@", 0), found.tag])
		info.pack_path = target
		if not loaded:
			Mods.add_installed(info, row[2])
		done.append(info)
	return {"installed": done, "errors": errors}


## The newer version the repository of an installed mod has: {"version" ("" if there is none), "error"}.
func newer(info: ModInfo) -> Dictionary:
	var source := ModLibrary.source_of(info).get_slice("@", 0)
	var found := await release(source)
	if found.error != "":
		return {"version": "", "error": found.error}
	var newer_one: bool = found.packs.has(info.id) and ModRequirements.compare(found.tag, info.version) > 0
	return {"version": found.tag.trim_prefix("v") if newer_one else "", "error": ""}


func _fetch(entry: Dictionary, target: String) -> String:
	var id: String = entry.id
	var repo: String = entry.repo.get_slice("@", 0)
	var tag: String = entry.repo.get_slice("@", 1)
	var url := "%s/repos/%s/releases/tags/%s" % [Net.arg("mods-api", GITHUB_API), repo, tag.uri_encode()]
	var release := await _request(url, "")
	if release.error != "":
		return tr("MODS_ERROR_HTTP") % [entry.repo, release.error]
	var asset_url := ""
	var data: Variant = JSON.parse_string(release.body.get_string_from_utf8())
	if typeof(data) == TYPE_DICTIONARY:
		for asset: Variant in data.get("assets", []):
			if typeof(asset) == TYPE_DICTIONARY and asset.get("name") == id + ".pck":
				asset_url = str(asset.get("browser_download_url", ""))
	if asset_url == "":
		return tr("MODS_ERROR_NO_ASSET") % [id, entry.repo, id + ".pck"]
	var file := await _request(asset_url, target)
	var error := ""
	if file.error != "":
		error = tr("MODS_ERROR_HTTP") % [entry.repo, file.error]
	else:
		var reader := PckReader.open(target)
		var info := reader.mod_info(id) if reader else null
		if info == null or info.version != entry.version or info.side != "both":
			error = tr("MODS_ERROR_BAD_PACK") % [id, entry.version]
		elif not ModRequirements.api_problem(info).is_empty():
			var reason := ModRequirements.api_problem(info)
			error = "%s: %s" % [id, tr(reason[0]) % reason.slice(1)]
	if error != "":
		DirAccess.remove_absolute(target)
	return error


## Returns {"body": PackedByteArray, "error": String}; with `file` the body is saved there instead.
func _request(url: String, file: String) -> Dictionary:
	var http := HTTPRequest.new()
	http.download_file = file
	http.timeout = 30.0 if file == "" else 300.0
	add_child(http)
	var err := http.request(url, HEADERS)
	if err != OK:
		http.queue_free()
		return {"body": PackedByteArray(), "error": error_string(err)}
	var response: Array = await http.request_completed
	http.queue_free()
	var error := ""
	if response[0] != HTTPRequest.RESULT_SUCCESS:
		error = "request %d" % response[0]
	elif response[1] != 200:
		error = "HTTP %d" % response[1]
	return {"body": response[3], "error": error}
