extends "res://tests/lib/case.gd"
## Installing from scratch, updating by parts, a whole download when the old install does not fit, and the list with
## and without the index and the network.


func run() -> void:
	publish("0.1.0", 1)
	publish("0.2.0", 2)
	publish("0.3.0-test1", 3, {"channel": "test"})

	var list := ReleaseIndex.fetch()
	eq(list.error, "", "the index is read")
	eq(list.source, "index", "from the index release")
	eq(list.versions.map(func(v: Dictionary) -> String: return v.version), ["0.3.0-test1", "0.2.0", "0.1.0"],
		"newest first")
	eq(list.versions[0].channel, "test", "a test version")
	eq(list.versions[1].notes, "Notes of 0.2.0", "its notes")
	eq(requests("/repos/").size(), 0, "the API is not asked")

	# From scratch.
	var first := install(list.versions[2])
	eq(first.phase, "done", "0.1.0 installs: %s %s" % [first.error, first.args])
	var record := Library.get_version("0.1.0")
	check(not record.is_empty() and Library.missing_file(record) == "", "0.1.0 is complete")
	eq(first.reused, 0, "nothing to reuse the first time")
	eq(int(first.received), int(first.total), "all of it downloaded")
	check(FileAccess.get_unix_permissions(Library.executable(record)) & FileAccess.UNIX_EXECUTE_OWNER != 0,
		"the program can be run")
	check(not DirAccess.dir_exists_absolute(Library.staging("0.1.0")), "nothing left of the download")
	eq(Files.sha256(str(record.dir).path_join("direction-down.pck")),
		Files.sha256(repo_dir().path_join("v0.1.0/direction-down-0.1.0-linux--direction-down.pck")), "the pack is whole")

	# The next version is put together from the first and what changed.
	clear_requests()
	var second := install(list.versions[1])
	eq(second.phase, "done", "0.2.0 installs: %s %s" % [second.error, second.args])
	var pack := repo_dir().path_join("v0.2.0/direction-down-0.2.0-linux--direction-down.pck")
	eq(Files.sha256(Library.folder("0.2.0").path_join("direction-down.pck")), Files.sha256(pack),
		"the updated pack is the release's, byte for byte")
	print("update: %d of %d bytes downloaded" % [second.received, second.total])
	check(int(second.received) < Files.length(pack) / 3, "a small part of it was downloaded")
	eq(int(second.received), int(second.to_receive), "as much as was said")
	check(requests("direction-down.pck").any(func(r: Dictionary) -> bool: return r.status == 206),
		"asked for parts")
	check(not second.full, "no whole download was needed")
	check(not Library.get_version("0.1.0").is_empty(), "the old version stays")

	# A damaged old install: the parts do not fit, the whole file comes instead.
	for version: String in ["0.1.0", "0.2.0"]:
		var path := Library.folder(version).path_join("direction-down.pck")
		var f := FileAccess.open(path, FileAccess.READ_WRITE)
		f.seek(300000)
		f.store_32(0xDEADBEEF)
		f.close()
	var third := install(list.versions[0])
	eq(third.phase, "done", "0.3.0 installs over damaged sources: %s %s" % [third.error, third.args])
	check(third.full, "by downloading it whole")
	eq(Files.sha256(Library.folder("0.3.0-test1").path_join("direction-down.pck")),
		Files.sha256(repo_dir().path_join("v0.3.0-test1/direction-down-0.3.0-test1-linux--direction-down.pck")),
		"the right file")

	# Repair: only the damaged part again.
	clear_requests()
	var repair := Library.job(list.versions[1], manifest(list.versions[1]), true)
	repair.run()
	eq(repair.state().phase, "done", "0.2.0 is repaired")
	eq(Files.sha256(Library.folder("0.2.0").path_join("direction-down.pck")), Files.sha256(pack), "as released")
	check(int(repair.state().received) < 400000, "repaired by a part: %d" % repair.state().received)

	# Without the index release the API says the same; test versions are GitHub's pre-releases.
	Files.remove(repo_dir().path_join("index"))
	for version: String in ["v0.1.0", "v0.2.0", "v0.3.0-test1"]:
		write_text(repo_dir().path_join(version + "/_release.json"), JSON.stringify({"body": "From the API",
			"prerelease": "test" in version, "published_at": "2026-12-20T10:00:00Z"}))
	var api := ReleaseIndex.fetch()
	eq(api.source, "api", "the API stands in")
	eq(api.versions.size(), 3, "all three")
	eq(api.versions[0].channel, "test", "pre-release is test")
	eq(api.versions[1].notes, "From the API", "the release's text")

	# GitHub's hourly limit: the list kept from before, and a clear reason.
	set_faults({"rate_limit": true})
	var limited := ReleaseIndex.fetch()
	eq(limited.source, "cache", "the kept list")
	check(limited.error.begins_with("ERR_RATE_LIMIT|"), "says it is the limit: " + limited.error)
	eq(limited.versions.size(), 3, "with its versions")
	set_faults({})

	# No network at all: the kept list, and what is installed stays.
	var web := ClientConfig.web
	ClientConfig.web = "http://127.0.0.1:1"
	var offline := ReleaseIndex.fetch()
	eq(offline.error, "ERR_OFFLINE", "offline")
	eq(offline.source, "cache", "the kept list")
	eq(Library.installed().size(), 3, "the installed versions are there")
	var repair_offline := Library.job(list.versions[1], Library.fetch_manifest(list.versions[1], Http.new()).manifest)
	repair_offline.retries = 1
	repair_offline.retry_delay = 0.05
	repair_offline.run()
	eq(repair_offline.state().phase, "done", "a kept manifest and installed files need no network")
	ClientConfig.web = web

	# Removing.
	check(Library.size_of("0.1.0") > 2000000, "its size is counted")
	eq(Library.remove("0.1.0"), "", "removed")
	check(Library.get_version("0.1.0").is_empty(), "gone")
	eq(Library.installed().size(), 2, "the others stay")


func manifest(entry: Dictionary) -> Dictionary:
	var out := Library.fetch_manifest(entry, Http.new())
	eq(out.error, "", "the manifest of " + entry.version)
	return out.manifest


func install(entry: Dictionary) -> Dictionary:
	var job := Library.job(entry, manifest(entry))
	return job.run()
