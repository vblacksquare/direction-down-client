class_name LogoIntro
extends CanvasLayer
## The logo coming alive over the first screen: the eyes open, the maw roars, the name falls in, and all of it fades
## from the screen that is ready behind. It begins with the very picture the engine shows while the program loads
## (assets/logo/splash.png), so the two are one. Any key or click ends it. The client has a copy.
## tools/logo_splash.gd draws that picture anew after a change to the mark.

## It begins to fade: what waits for the first screen to be seen may start.
signal leaving

const LAYER := 90
## When, in seconds: it begins to go, and is gone.
const LEAVES := 1.75
const LENGTH := 2.1
## The most one frame moves it on: the first frames after a start are long ones.
const MAX_STEP := 0.04
## The mark's side and its middle, and the name's width and top, in shares of the picture's height (the middle: of the
## height, from the top).
const MARK := 0.54
const MARK_AT := 0.36
const TITLE := 0.46
const TITLE_AT := 0.64

## Without movement: the finished logo shows and fades.
var still := false
var time := 0.0
var mark := LogoMark.new()
var title := LogoTitle.new()
var _left := false
var _group := CanvasGroup.new()
var _back := ColorRect.new()
var _guard := Control.new()


## Not for bots, servers and tests, which have nobody to see it.
static func wanted() -> bool:
	return DisplayServer.get_name() != "headless"


func _init() -> void:
	name = "LogoIntro"
	layer = LAYER
	_back.color = UiStyle.ink
	title.behind = UiStyle.ink
	# Drawn as one picture, so that nothing shows through anything while it fades.
	_group.fit_margin = 0.0
	_group.clear_margin = 0.0
	add_child(_group)
	for part: Control in [_back, title, mark]:
		_group.add_child(part)
	# The screen behind is not clicked by accident.
	_guard.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_guard)
	_guard.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	get_viewport().size_changed.connect(_layout)
	_layout()
	_pose()


func _process(delta: float) -> void:
	time += minf(delta, MAX_STEP)
	if time >= LEAVES and not _left:
		_left = true
		leaving.emit()
	if time >= LENGTH:
		queue_free()
		return
	_pose()


func _input(event: InputEvent) -> void:
	var pressed := event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton \
		or event is InputEventScreenTouch
	if pressed and event.is_pressed() and not event.is_echo():
		get_viewport().set_input_as_handled()
		skip()


## Goes at once, from whatever it shows.
func skip() -> void:
	time = maxf(time, LEAVES)


func _layout() -> void:
	var full := get_viewport().get_visible_rect().size
	_back.size = full
	# As the engine fits the splash: the whole 16:9 picture is in sight.
	var tall := minf(full.y, full.x * 9.0 / 16.0)
	var middle := full * 0.5
	mark.size = Vector2.ONE * MARK * tall
	mark.position = middle + Vector2(0, (MARK_AT - 0.5) * tall) - mark.size * 0.5
	mark.pivot_offset = mark.size * 0.5
	title.size = Vector2(TITLE, TITLE * LogoTitle.ASPECT) * tall
	title.position = middle + Vector2(-title.size.x * 0.5, (TITLE_AT - 0.5) * tall)


## Everything as it is at `time`.
func _pose() -> void:
	_group.self_modulate.a = 1.0 - smoothstep(LEAVES, LENGTH, time)
	if still:
		return
	mark.big_eye = _spring(0.12, 0.38)
	mark.small_eye = _spring(0.28, 0.5)
	# The bite: tighter for a moment, wide open, and back to rest.
	var open := smoothstep(0.62, 0.74, time)
	var rest := smoothstep(0.84, 1.12, time)
	mark.jaw = lerpf(lerpf(LogoMark.CLENCHED, 95.0, open), 0.0, rest)
	var roar := open * (1.0 - rest)
	mark.scale = Vector2.ONE * (1.0 + 0.07 * roar)
	mark.rotation = sin(time * 75.0) * 0.014 * roar
	title.upper = smoothstep(0.88, 1.06, time)
	title.lower = _spring(1.0, 1.24)


## From 0 to 1 between two moments, a little past it on the way.
func _spring(from: float, to: float) -> float:
	if time <= from:
		return 0.0
	var t := minf((time - from) / (to - from), 1.0) - 1.0
	return 1.0 + 2.7 * t * t * t + 1.7 * t * t
