class_name ReleaseIndex
## The list of versions: versions.json (the game) and client.json (this client) of the index release, which cost
## nothing of GitHub's hourly allowance, or the releases API when there is neither. The last good list is kept, so that
## with no network everything installed is still there. Blocking: run it in a thread (Worker).
##
## Two files, as the game and the client are released from two repositories, which know nothing of each other: with one
## file, two releases at the same time would each put back a list without the other's.

const CACHE := "versions.json"
const API_PAGE := 40


## {"versions": [entries, newest first], "client": entry or {}, "source": "index"|"api"|"cache"|"none",
## "error": "" or "ERR_...|values"}. An entry: {"version", "channel" ("stable"/"test"), "date", "title", "notes",
## "manifest" (whole address), "mod_api", "sizes" ({platform: bytes})}.
static func fetch(cancelled: Callable = Callable()) -> Dictionary:
	if not ClientConfig.has_repo():
		return cached()
	var http := Http.new()
	http.cancelled = cancelled
	var out := _from_index(http)
	if out.error == "ERR_NOT_FOUND":
		out = _from_api(http)
	http.close()
	if out.error == "":
		JsonFile.write(ClientConfig.cache_dir().path_join(CACHE), {"versions": out.versions, "client": out.client,
			"fetched": int(Time.get_unix_time_from_system()), "repo": ClientConfig.repo})
		return out
	var kept := cached()
	kept.error = out.error
	return kept


## What was last read, without asking anyone.
static func cached() -> Dictionary:
	var data := JsonFile.read(ClientConfig.cache_dir().path_join(CACHE))
	if not ClientConfig.has_repo() or not data.get("versions") is Array or data.get("repo") != ClientConfig.repo:
		return {"versions": [], "client": {}, "source": "none", "error": "", "fetched": 0}
	return {"versions": _clean(data.versions, ""), "client": _client(data.get("client"), ""), "source": "cache",
		"error": "", "fetched": int(data.get("fetched", 0))}


static func _from_index(http: Http) -> Dictionary:
	var game := _list(http, "versions.json", "versions", TYPE_ARRAY)
	if game.error not in ["", "ERR_NOT_FOUND"]:
		return {"versions": [], "client": {}, "source": "none", "error": game.error}
	# Either may be there without the other: the first client is released before the first game. A client's list that
	# cannot be read only means that no newer client is offered this time.
	var own := _list(http, "client.json", "client", TYPE_DICTIONARY)
	if game.error != "" and own.error != "":
		return {"versions": [], "client": {}, "source": "none", "error": "ERR_NOT_FOUND"}
	var base := ClientConfig.releases_url()
	# GitHub answers 404 for the better part of a minute after a list is replaced: what was known stays.
	return {"versions": _clean(game.found, base) if game.error == "" else cached().versions,
		"client": _client(own.found, base) if own.error == "" else {}, "source": "index", "error": "",
		"fetched": int(Time.get_unix_time_from_system())}


## One list of the index release: {"error": "" or "ERR_...|values", "found": what stands under `key`}.
static func _list(http: Http, file: String, key: String, type: int) -> Dictionary:
	var answer := http.fetch(ClientConfig.index_url(file))
	if answer.error != "":
		return {"error": error_of(answer), "found": null}
	var data: Variant = JSON.parse_string(answer.body.get_string_from_utf8())
	if not data is Dictionary or int(data.get("format", 0)) != 1 or typeof(data.get(key)) != type:
		return {"error": "ERR_MANIFEST", "found": null}
	return {"error": "", "found": data[key]}


static func _from_api(http: Http) -> Dictionary:
	var url := "%s/repos/%s/releases?per_page=%d" % [ClientConfig.api, ClientConfig.repo, API_PAGE]
	var answer := http.fetch(url)
	if answer.error != "":
		return _failed(answer)
	var data: Variant = JSON.parse_string(answer.body.get_string_from_utf8())
	if not data is Array:
		return {"versions": [], "client": {}, "source": "none", "error": "ERR_MANIFEST"}
	var found: Array = []
	var client := {}
	for release: Variant in data:
		if not release is Dictionary or release.get("draft", false):
			continue
		var manifest := ""
		for asset: Variant in release.get("assets", []):
			if asset is Dictionary and asset.get("name") == "manifest.json":
				manifest = str(asset.get("browser_download_url", ""))
		if manifest == "":
			continue
		var tag := str(release.get("tag_name", ""))
		var entry := {"version": tag.trim_prefix("client-").trim_prefix("v"), "manifest": manifest,
			"channel": "test" if release.get("prerelease", false) else "stable",
			"date": str(release.get("published_at", "")).left(10), "title": str(release.get("name", "")),
			"notes": str(release.get("body", "")), "mod_api": "", "sizes": {}}
		if not is_version(entry.version):
			continue
		if not tag.begins_with("client-"):
			found.append(entry)
		elif client.is_empty() or VersionOrder.newer(entry.version, client.version):
			client = entry
	return {"versions": _clean(found, ""), "client": client, "source": "api", "error": "",
		"fetched": int(Time.get_unix_time_from_system())}


## Whether `version` may be the name of a folder of the client's data: the game's versions and the client's own.
## ".old" and ".gone" are what a swap and a removal leave (Library), and Windows drops a dot at the end.
static func is_version(version: String) -> bool:
	return RegEx.create_from_string("^[0-9A-Za-z][0-9A-Za-z._+-]{0,40}$").search(version) != null \
		and not version.ends_with(".") and not version.ends_with(".old") and not version.ends_with(".gone")


## The entry of the newer client, {} if there is none that will do.
static func _client(raw: Variant, base: String) -> Dictionary:
	var out := _clean([raw], base)
	return {} if out.is_empty() else out[0]


static func _clean(list: Array, base: String) -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	for raw: Variant in list:
		if not raw is Dictionary or not is_version(str(raw.get("version", ""))) or seen.has(str(raw.version)) \
				or str(raw.get("manifest", "")) == "":
			continue
		seen[str(raw.version)] = true
		var entry: Dictionary = raw.duplicate()
		entry["version"] = str(entry.version)
		if base != "":
			entry.manifest = ClientConfig.resolve(str(entry.manifest), base)
		entry["channel"] = "test" if str(entry.get("channel", "stable")) != "stable" else "stable"
		for key: String in ["date", "title", "notes", "mod_api"]:
			entry[key] = str(entry.get(key, ""))
		if not entry.get("sizes") is Dictionary:
			entry["sizes"] = {}
		out.append(entry)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return VersionOrder.newer(a.version, b.version))
	return out


static func _failed(answer: Dictionary) -> Dictionary:
	return {"versions": [], "client": {}, "source": "none", "error": error_of(answer)}


## The words of a failed request; also GitHub's "enough for this hour".
static func error_of(answer: Dictionary) -> String:
	if answer.error == "offline":
		return "ERR_OFFLINE"
	if answer.error == "interrupted":
		return "ERR_INTERRUPTED"
	if answer.error == "refused":
		return "ERR_ADDRESS"
	var status := int(answer.status)
	if status == 429 or (status == 403 and str(answer.headers.get("x-ratelimit-remaining", "")) == "0"):
		var reset := int(str(answer.headers.get("x-ratelimit-reset", "0")))
		var minutes := maxi(ceili((reset - Time.get_unix_time_from_system()) / 60.0), 1)
		return "ERR_RATE_LIMIT|%d" % mini(minutes, 60)
	if status == 404:
		return "ERR_NOT_FOUND"
	return "ERR_HTTP|%d" % status
