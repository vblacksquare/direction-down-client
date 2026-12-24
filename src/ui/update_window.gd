class_name UpdateWindow
extends Dialog
## A newer client is out: what is new in it, then its download, then the restart into it. Put off, it leaves a note on
## the home page and asks again at the next start.

const NOTES_HEIGHT := 230.0

var app: App
## "offer", "loading", "failed" or "ready".
var step := ""
var version := ""

var _column: VBoxContainer
var _bar: InkBar
var _amount: Label


static func open(parent: Control, of: App) -> UpdateWindow:
	var w := UpdateWindow.new()
	w.app = of
	parent.add_child(w)
	w._column = w.frame()
	w._column.custom_minimum_size = Vector2(520, 0)
	of.changed.connect(w._changed)
	if of.client_ready != "":
		w._ready_to_restart()
	else:
		w._offer()
	return w


## Downloads the newer client; the window goes on from there by itself.
func start() -> void:
	if app.busy():
		_failed("NOTE_BUSY")
		return
	_show("loading", Kit.word("CL_CLIENT_LOADING") % version)
	_column.add_child(Kit.wrapped(Kit.word("CL_CLIENT_LOADING_BODY"), 17, Color(UiStyle.bone, 0.86)))
	_bar = InkBar.new()
	_column.add_child(_bar)
	_amount = Kit.text("", 15, UiStyle.text_dim)
	_column.add_child(_amount)
	_buttons(Kit.word("CL_IN_BACKGROUND"), "", Callable())
	app.failures.erase("client")
	app.install_client_update()


func _offer() -> void:
	var entry: Dictionary = app.index.client
	version = str(entry.version)
	_show("offer", Kit.word("CL_CLIENT_NEW_TITLE") % version)
	_column.add_child(Kit.wrapped(Kit.word("CL_CLIENT_NEW_BODY") % SelfUpdate.own_version(), 17,
		Color(UiStyle.bone, 0.86)))
	var size_bytes := int(entry.sizes.get(ClientConfig.platform, 0))
	if size_bytes > 0:
		_column.add_child(Kit.text(Kit.word("CL_SIZE") % Kit.bytes(size_bytes), 15, UiStyle.text_dim))
	var notes := Kit.notes(str(entry.notes), str(entry.title))
	if notes != "":
		_column.add_child(Kit.caption(Kit.word("CL_NEWS"), 22))
		var words := Kit.rich(notes, 16)
		var scroll := Kit.scroll(words)
		_column.add_child(scroll)
		# As high as the notes are, up to a limit: longer ones are scrolled.
		var fit := func() -> void: scroll.custom_minimum_size.y = minf(words.get_content_height() + 8.0, NOTES_HEIGHT)
		words.finished.connect(fit)
		words.resized.connect(fit)
	_buttons(Kit.word("CL_NOT_NOW"), Kit.word("CL_UPDATE"), start)


func _failed(error: String) -> void:
	_show("failed", Kit.word("CL_CLIENT_FAILED"))
	_column.add_child(Kit.wrapped(Kit.error_text(error), 17, UiStyle.gold))
	_buttons(Kit.word("CL_CLOSE"), Kit.word("CL_RETRY"), start)


func _ready_to_restart() -> void:
	version = app.client_ready
	_show("ready", Kit.word("CL_CLIENT_READY_TITLE") % version)
	_column.add_child(Kit.wrapped(Kit.word("CL_CLIENT_READY_BODY"), 17, Color(UiStyle.bone, 0.86)))
	_buttons(Kit.word("CL_NOT_NOW"), Kit.word("CL_RESTART"), restart)


func restart() -> void:
	if not app.restart_into_update():
		_failed("ERR_CLIENT_RESTART")


func _changed() -> void:
	if step != "loading" or is_queued_for_deletion():
		return
	if app.client_ready != "":
		# Watched to its end, it restarts by itself; not over something else that is under way.
		_ready_to_restart()
		if not app.occupied():
			restart()
	elif app.failures.has("client"):
		_failed(app.failures.client)


func _process(_delta: float) -> void:
	if step != "loading":
		return
	var state := app.progress()
	if state.is_empty():
		return
	_bar.value = float(state.done) / maxf(float(state.total), 1.0)
	if int(state.total) > 0:
		_amount.text = "%s / %s" % [Kit.bytes(int(state.done)), Kit.bytes(int(state.total))]


func _show(to: String, title: String) -> void:
	step = to
	_bar = null
	Kit.clear(_column)
	_column.add_child(Kit.caption(title, 34))
	_column.add_child(UiTheme.rule())


## The way out on the left, what goes on on the right ("" for none).
func _buttons(no: String, yes: String, action: Callable) -> void:
	_column.add_child(Kit.gap(4))
	var row := Kit.row(12)
	row.alignment = BoxContainer.ALIGNMENT_END
	_no = Kit.button(no, close)
	_no.set_meta("back", true)
	row.add_child(_no)
	_yes = null
	if yes != "":
		_yes = Kit.primary(yes, action, 24)
		row.add_child(_yes)
	_column.add_child(row)
	(_yes if _yes else _no).grab_focus()
