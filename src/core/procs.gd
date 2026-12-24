class_name Procs
## Processes of this computer that this one may not have started (OS.is_process_running knows only its own).


## Whether process `pid` runs and is `program` (the file name of what it runs): the system gives an id of a process
## that ended to another, which must not be taken for it.
static func runs(pid: int, program: String) -> bool:
	if pid <= 0 or program == "":
		return false
	var out: Array = []
	if OS.get_name() == "Windows":
		OS.execute("tasklist", ["/FI", "PID eq %d" % pid, "/FO", "CSV", "/NH"], out)
		var text := "".join(out)
		# tasklist writes in the console's code page: a name beyond ASCII cannot be compared.
		if program.to_utf8_buffer().size() != program.length():
			return '"%d"' % pid in text
		return program.to_lower() in text.to_lower()
	if OS.execute("ps", ["-p", str(pid), "-o", "command="], out) != 0:
		return false
	return program in "".join(out)
