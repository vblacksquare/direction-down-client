extends "res://tests/lib/case.gd"
## A download that breaks off, is stopped, comes wrong, has no room, or meets a server that knows no parts: what was
## installed stays whole, and what was downloaded is not asked for twice.

const PACK := "direction-down-0.2.0-linux--direction-down.pck"

var entry: Dictionary
var manifest: Dictionary


func run() -> void:
	publish("0.2.0", 2)
	entry = ReleaseIndex.fetch().versions[0]
	manifest = Library.fetch_manifest(entry, Http.new()).manifest
	var pack := repo_dir().path_join("v0.2.0/" + PACK)
	var size := Files.length(pack)

	# Twice the connection closes in the middle: the job takes it up where it broke.
	clear_requests()
	set_faults({"drop": {PACK: {"after": 500000, "times": 2}}})
	var state := job().run()
	eq(state.phase, "done", "resumed by itself: %s %s" % [state.error, state.args])
	eq(installed_sum(), Files.sha256(pack), "the right file")
	var ranges := requests("/cdn/").filter(func(r: Dictionary) -> bool: return PACK in r.path and ".json" not in r.path)
	eq(ranges.map(func(r: Dictionary) -> String: return r.range), ["", "bytes=500000-", "bytes=1000000-"],
		"each time from where it stood")
	reset()

	# It keeps breaking off with nothing new: it gives up, keeps the part, and the next try goes on from it.
	set_faults({"drop": {PACK: {"after": 200000, "times": 1}}, "status": {}})
	var first := job()
	first.retries = 0
	state = first.run()
	eq(state.phase, "failed", "gives up")
	check(state.error in ["ERR_INTERRUPTED"], "because it broke off: " + str(state.error))
	check(Library.get_version("0.2.0").is_empty(), "nothing half installed")
	check(Library.has_part("0.2.0"), "the part is kept")
	eq(Files.length(Library.staging("0.2.0").path_join("direction-down.pck.part")), 200000, "as far as it came")
	clear_requests()
	state = job().run()
	eq(state.phase, "done", "goes on")
	check(requests(PACK).any(func(r: Dictionary) -> bool: return r.range == "bytes=200000-"), "from 200000")
	check(int(state.received) < int(state.total) - 190000, "only the rest was downloaded")
	eq(installed_sum(), Files.sha256(pack), "the right file")
	reset()

	# Stopped by the player in the middle, and gone on with.
	set_faults({"rate": 1500000})
	var slow := job()
	slow.start()
	await until(func() -> bool: return int(slow.state().done) > 300000, 20.0, "some of it")
	slow.pause()
	await until(slow.is_over, 10.0, "stopping")
	slow.finish()
	eq(slow.state().phase, "paused", "paused")
	var kept := int(slow.state().done)
	check(kept > 300000 and kept < size, "partly done: %d" % kept)
	set_faults({})
	state = job().run()
	eq(state.phase, "done", "gone on with")
	check(int(state.received) <= int(state.total) - kept + 100000, "without what it had")
	eq(installed_sum(), Files.sha256(pack), "the right file")
	reset()

	# Bytes come wrong once: again. Every time: said so, and nothing installed.
	set_faults({"corrupt": {PACK: {"times": 1}}})
	state = job().run()
	eq(state.phase, "done", "one bad download is taken again")
	eq(installed_sum(), Files.sha256(pack), "the right file")
	reset()
	set_faults({"corrupt": {PACK: {}}})
	state = job().run()
	eq(state.phase, "failed", "always wrong")
	eq(state.error, "ERR_DAMAGED", "says the file is damaged")
	check(Library.get_version("0.2.0").is_empty(), "not installed")
	reset()
	set_faults({})

	# No room: nothing is downloaded at all.
	clear_requests()
	var tight := job()
	tight.free_space = 1000000
	state = tight.run()
	eq(state.error, "ERR_NO_SPACE", "no room")
	eq(requests(PACK).filter(func(r: Dictionary) -> bool: return ".json" not in r.path).size(), 0,
		"said before downloading")
	reset()

	# A server that answers every request with the whole file.
	set_faults({"no_range": true, "drop": {PACK: {"after": 400000, "times": 1}}})
	state = job().run()
	eq(state.phase, "done", "without ranges too: %s %s" % [state.error, state.args])
	eq(installed_sum(), Files.sha256(pack), "the right file")
	reset()
	set_faults({})

	# A repair that fails leaves the installed version as it was.
	eq(job().run().phase, "done", "installed")
	var before := installed_sum()
	set_faults({"status": {PACK: 500}})
	var broken := Library.folder("0.2.0").path_join("direction-down.pck")
	var f := FileAccess.open(broken, FileAccess.READ_WRITE)
	f.seek(1000)
	f.store_32(12345)
	f.close()
	var repair := Library.job(entry, manifest, true)
	repair.retries = 1
	repair.retry_delay = 0.05
	state = repair.run()
	eq(state.phase, "failed", "the server fails")
	eq(state.error, "ERR_HTTP", "and it is said")
	check(not Library.get_version("0.2.0").is_empty(), "the install is still there")
	set_faults({})
	state = Library.job(entry, manifest, true).run()
	eq(state.phase, "done", "repaired once the server is well")
	eq(installed_sum(), before, "as it was")

	# Asset names and paths of a manifest cannot lead outside.
	var evil := manifest.duplicate(true)
	evil.platforms.linux.files[0].path = "../../outside"
	var refused := Library.job(entry, evil)
	eq(refused.run().error, "ERR_MANIFEST", "a path outside is refused")


func job() -> InstallJob:
	var out := Library.job(entry, manifest)
	out.retry_delay = 0.05
	return out


func installed_sum() -> String:
	return Files.sha256(Library.folder("0.2.0").path_join("direction-down.pck"))


func reset() -> void:
	Library.remove("0.2.0")
	Files.remove(Library.staging("0.2.0"))
	set_faults({})
