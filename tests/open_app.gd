extends "res://tests/lib/case.gd"
## macOS: the system opens the game, so that it is not a part of the client (Launcher): what it is told, that its end,
## its crash and Stop are seen, and what happens if the system would not open it. Elsewhere only the choice is checked.

const PROGRAM := "Test Game.app/Contents/MacOS/Test Game"


func run() -> void:
	check(Launcher.opens_apps("macOS", "15.0.0") and Launcher.opens_apps("macOS", "26.1"), "macOS 15 and later")
	check(not Launcher.opens_apps("macOS", "14.7.1") and not Launcher.opens_apps("Windows", "10.0.26100")
		and not Launcher.opens_apps("Linux", ""), "nowhere else")
	eq(Launcher.app_of("/a b/Direction Down.app/Contents/MacOS/Direction Down"), "/a b/Direction Down.app", "its app")
	eq(Launcher.app_of("/games/direction-down.x86_64"), "", "a program without one")
	if not Launcher.opens_apps(OS.get_name(), OS.get_version()):
		return
	var record := _make_app("trap 'exit 0' TERM\nsleep 30 & wait")
	var launcher := Launcher.new()
	eq(launcher.launch(record), "", "started")
	check(launcher.opened, "by the system")
	await until(func() -> bool: return FileAccess.file_exists(work.path_join("launched.txt")), 15.0, "the game starts")
	await pause_for(0.3)
	var told := FileAccess.get_file_as_string(work.path_join("launched.txt")).split("\n", false)
	eq(told, launcher.arguments(record), "told all, a folder with a space in its name too")
	eq(FileAccess.get_file_as_string(work.path_join("parent.txt")).strip_edges(), "1", "not a child of the client")
	eq(FileAccess.get_file_as_string(work.path_join("home.txt")).strip_edges(), OS.get_environment("HOME"), "the same home")
	check(launcher.is_running(), "runs")
	var next := Launcher.new()
	check(next.adopt() and next.is_running(), "a client started later sees it")
	next.stop()
	await until(func() -> bool: return not launcher.is_running(), 10.0, "stopped by it, and seen to have ended")
	eq(launcher.exit_code(), 0, "no crash")
	eq(launcher.crash_report(work.path_join("none")), "", "no report")

	record = _make_app("echo again >> '%s/runs.txt'; exit 0" % work)
	eq(launcher.launch(record), "", "started again")
	await until(func() -> bool: return not launcher.is_running(), 15.0, "ends by itself")
	await pause_for(1.0)
	check(launcher.opened and not launcher.is_running(), "a game that ended at once")
	eq(FileAccess.get_file_as_string(work.path_join("runs.txt")), "again\n", "is not started twice")
	var reports := work.path_join("reports")
	write_text(reports.path_join("Test Game Client-2026-12-25-020000.ips"), "of another program")
	eq(launcher.crash_report(reports), "", "another program's crash is not the game's")
	write_text(reports.path_join("Test Game-2026-12-25-020000.ips"), "{}")
	eq(launcher.crash_report(reports).get_file(), "Test Game-2026-12-25-020000.ips", "its crash is found")
	launcher._started_unix += 100.0
	eq(launcher.crash_report(reports), "", "an old one is not")

	# Its Info.plist names a program that is not there: the system refuses to open it.
	DirAccess.remove_absolute(work.path_join("launched.txt"))
	DirAccess.remove_absolute(launcher.log_path)
	record = _make_app("sleep 1", false)
	eq(launcher.launch(record), "", "started")
	await until(func() -> bool: return not launcher.is_running(), 20.0, "ends")
	check(not launcher.opened and FileAccess.file_exists(work.path_join("launched.txt")), "started by the client itself")


## An app whose program is a script: writes down what it was told, by whom and its home, then does `tail`.
func _make_app(tail: String, opens: bool = true) -> Dictionary:
	var dir := work.path_join("app %d" % Time.get_ticks_usec())
	write_text(dir.path_join(PROGRAM), "#!/bin/sh\necho game > \"$2\"\necho $PPID > '%s/parent.txt'\necho \"$HOME\" > '%s/home.txt'\n" % [work, work]
		+ "for a in \"$@\"; do echo \"$a\"; done > '%s/launched.txt'\n%s\n" % [work, tail])
	OS.execute("/bin/chmod", ["+x", dir.path_join(PROGRAM)])
	write_text(dir.path_join("Test Game.app/Contents/Info.plist"), '<?xml version="1.0" encoding="UTF-8"?>\n'
		+ '<plist version="1.0"><dict><key>CFBundleExecutable</key><string>%s</string>' % ("Test Game" if opens else "None")
		+ '<key>CFBundleIdentifier</key><string>io.github.directiondown.testgame</string><key>LSUIElement</key><true/>'
		+ '<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleName</key><string>Test Game</string></dict></plist>')
	return {"version": "0.1.0", "dir": dir, "run": PROGRAM, "files": []}
