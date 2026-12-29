extends Node
## Starts the client: reads its settings, hands over to a newer client if one is installed, builds the screen.

var app: App
var shell: Shell


func _ready() -> void:
	ClientConfig.load_all(Net.args)
	Prefs.load_file()
	get_window().min_size = Vector2i(960, 540)
	if not ClientLock.take():
		Lang.load_all()
		add_child(AlreadyOpen.new())
		return
	Library.recover()
	if SelfUpdate.redirect():
		get_tree().quit()
		return
	Engine.max_fps = 60
	app = App.new()
	add_child(app)
	app.handed_over.connect(get_tree().quit)
	shell = Shell.new()
	shell.app = app
	add_child(shell)
	if LogoIntro.wanted():
		var logo := LogoIntro.new()
		logo.still = Kit.calm
		# Last, so that it is the first to hear a key.
		add_child(logo)
	app.refresh()
	# Come this far, this client may be started again.
	await get_tree().process_frame
	SelfUpdate.mark_healthy()
	if SelfUpdate.just_updated():
		app.notice.emit("NOTE_CLIENT_UPDATED", [SelfUpdate.own_version()], "good")


func _exit_tree() -> void:
	ClientLock.release()
