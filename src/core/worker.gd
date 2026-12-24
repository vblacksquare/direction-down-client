class_name Worker
## Runs a blocking call (network, hashing) in a thread and gives its result to the caller's `await`.


static func run(tree: SceneTree, work: Callable) -> Variant:
	var thread := Thread.new()
	thread.start(work)
	while thread.is_alive():
		await tree.process_frame
	return thread.wait_to_finish()
