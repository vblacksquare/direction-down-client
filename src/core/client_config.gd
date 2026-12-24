class_name ClientConfig
## Where things are: the repository on GitHub the releases are in (github.json, the one place its address lives) and
## the folders of the client's data. The command line overrides both, for tests and mirrors:
## --repo=owner/name --github-web=URL --github-api=URL --data-dir=PATH --platform=windows|linux|macos

const FILE := "res://github.json"

static var repo := ""
static var web := ""
static var api := ""
## --mods-api=URL, the address the game's mod code asks (ModDownloader), "" for GitHub's.
static var mods_api := ""
## The release that only carries the list of versions and the mod catalogue.
static var index_tag := "index"
static var data_dir := ""
static var platform := ""


static func load_all(args: Dictionary) -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(FILE))
	var file: Dictionary = data if data is Dictionary else {}
	repo = str(args.get("repo", file.get("repo", "")))
	web = str(args.get("github-web", file.get("web", "https://github.com"))).trim_suffix("/")
	api = str(args.get("github-api", file.get("api", "https://api.github.com"))).trim_suffix("/")
	mods_api = str(args.get("mods-api", "")).trim_suffix("/")
	index_tag = str(file.get("index_tag", "index"))
	data_dir = str(args.get("data-dir", "")).trim_suffix("/")
	if data_dir == "":
		data_dir = OS.get_user_data_dir()
	platform = str(args.get("platform", ""))
	if platform == "":
		platform = {"Windows": "windows", "macOS": "macos"}.get(OS.get_name(), "linux")


## Whether an address is set, as "owner/name". Without one the client asks nobody for anything: it is shipped empty,
## so that no name we do not own is ever trusted with a player's computer.
static func has_repo() -> bool:
	return RegEx.create_from_string("^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$").search(repo) != null


## Where the files of releases are: relative addresses of the index are from here.
static func releases_url() -> String:
	return "%s/%s/releases/download/" % [web, repo]


static func index_url(file: String) -> String:
	return releases_url() + index_tag + "/" + file


## `address` as it is if it is whole, else from the folder of `base`.
static func resolve(address: String, base: String) -> String:
	if address.begins_with("http://") or address.begins_with("https://"):
		return address
	return base.substr(0, base.rfind("/") + 1) + address


static func versions_dir() -> String:
	return data_dir.path_join("versions")


static func downloads_dir() -> String:
	return data_dir.path_join("downloads")


static func mods_dir() -> String:
	return data_dir.path_join("mods")


static func mods_cfg() -> String:
	return data_dir.path_join("mods.cfg")


static func cache_dir() -> String:
	return data_dir.path_join("cache")


static func client_dir() -> String:
	return data_dir.path_join("client")


static func logs_dir() -> String:
	return data_dir.path_join("logs")


static func backups_dir() -> String:
	return data_dir.path_join("backups")


static func settings_path() -> String:
	return data_dir.path_join("client.cfg")
