extends SceneTree
## Runs tests/<name>.gd (--test=name). The test is loaded once the autoloads are there, so that it and all it uses
## may name them.


func _initialize() -> void:
	_start.call_deferred()


func _start() -> void:
	await process_frame
	var net := root.get_node("Net")
	var script := load("res://tests/%s.gd" % net.args.get("test", "")) as GDScript
	if script == null or not script.can_instantiate():
		print("FAILED: no test to run")
		quit(1)
		return
	var test: Node = script.new()
	root.add_child(test)
	var failures: int = await test.start()
	quit(0 if failures == 0 else 1)
