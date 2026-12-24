class_name ClientLock
## One client at a time over a folder of data: two would move the same files about. client.lock holds who has it,
## the process id and the name of its program. It holds only while that process runs that program, so one left behind
## by a crash or a power cut shuts nobody out.

const FILE := "client.lock"
## Two started at the same moment both write; after this long, the one whose writing stayed goes on.
const SETTLE_MS := 250


static func path() -> String:
	return ClientConfig.data_dir.path_join(FILE)


## Takes the lock. False if another client that runs has it.
static func take() -> bool:
	if held_by_other():
		return false
	DirAccess.make_dir_recursive_absolute(ClientConfig.data_dir)
	# Written beside it under a name of this process's own, so that two never write one file.
	var beside := "%s.%d" % [path(), OS.get_process_id()]
	var file := FileAccess.open(beside, FileAccess.WRITE)
	if file == null:
		# A data folder that cannot be written: installing will say so. The player is not shut out for it.
		return true
	file.store_string(JSON.stringify({"pid": OS.get_process_id(), "program": OS.get_executable_path().get_file()}))
	file.close()
	if DirAccess.rename_absolute(beside, path()) != OK:
		DirAccess.remove_absolute(beside)
		return not held_by_other()
	OS.delay_msec(SETTLE_MS)
	return not held_by_other()


## Gives the lock up, if it is this process's.
static func release() -> void:
	if int(JsonFile.read(path()).get("pid", 0)) == OS.get_process_id():
		DirAccess.remove_absolute(path())


static func held_by_other() -> bool:
	var held := JsonFile.read(path())
	var pid := int(held.get("pid", 0))
	return pid != OS.get_process_id() and Procs.runs(pid, str(held.get("program", "")))
