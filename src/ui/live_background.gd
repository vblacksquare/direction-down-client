class_name LiveBackground
extends Control
## Frames of the game behind every page: each slowly zooms and drifts and melts into the next, motes float over it,
## and ink darkens the side the text is on.

const FRAMES := ["towers", "warden", "lineup", "ring", "climb", "face", "swarm"]
const HOLD := 11.0
const FADE := 2.4
const ZOOM := 0.07

var _slides: Array[TextureRect] = []
var _shown := 0
var _index := 0
var _age := 0.0
var _motes: CPUParticles2D
var _shade: Control
## How much darker the whole picture is while a page of panels covers it.
var dim := 0.0
var _dim := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for i in 2:
		var slide := TextureRect.new()
		slide.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		slide.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		slide.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slide.modulate.a = 0.0
		add_child(slide)
		_slides.append(slide)
	_motes = CPUParticles2D.new()
	_motes.amount = 60
	_motes.lifetime = 14.0
	_motes.preprocess = 14.0
	_motes.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_motes.direction = Vector2(1, -0.25)
	_motes.spread = 20.0
	_motes.gravity = Vector2.ZERO
	_motes.initial_velocity_min = 8.0
	_motes.initial_velocity_max = 24.0
	_motes.scale_amount_min = 1.0
	_motes.scale_amount_max = 3.0
	var fade := Gradient.new()
	fade.offsets = [0.0, 0.2, 0.8, 1.0]
	fade.colors = [Color(Ink.BONE, 0.0), Color(Ink.BONE, 0.32), Color(Ink.SPIRIT, 0.24), Color(Ink.SPIRIT, 0.0)]
	_motes.color_ramp = fade
	add_child(_motes)
	_shade = Control.new()
	_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shade.draw.connect(_draw_shade)
	add_child(_shade)
	_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_fit)
	_fit()
	_show(0, true)


func _process(delta: float) -> void:
	_age += delta
	if _age >= HOLD:
		_show(_index + 1, false)
	var front := _slides[_shown]
	var back := _slides[1 - _shown]
	front.modulate.a = clampf(front.modulate.a + delta / FADE, 0.0, 1.0)
	if front.modulate.a >= 1.0:
		back.modulate.a = 0.0
	for slide in _slides:
		if slide.texture and not Kit.calm:
			var t: float = slide.get_meta("age") + delta
			slide.set_meta("age", t)
			_place(slide, t)
	_motes.emitting = not Kit.calm
	_motes.visible = not Kit.calm
	_dim = move_toward(_dim, dim, delta * 2.5)
	_shade.modulate = Color.WHITE
	_shade.queue_redraw()


## A still of one frame, for the captures of the screens.
func show_frame(name: String) -> void:
	var at := FRAMES.find(name)
	if at >= 0:
		_show(at, true)


func _show(at: int, at_once: bool) -> void:
	_index = posmod(at, FRAMES.size())
	_age = 0.0
	_shown = 1 - _shown
	var slide := _slides[_shown]
	slide.texture = load("res://art/%s.jpg" % FRAMES[_index])
	slide.set_meta("age", 0.0)
	slide.set_meta("way", 1.0 if _index % 2 == 0 else -1.0)
	slide.modulate.a = 1.0 if at_once else 0.0
	move_child(slide, 1)  # above the other one
	if at_once:
		_slides[1 - _shown].modulate.a = 0.0
	_place(slide, 0.0)


func _fit() -> void:
	for slide in _slides:
		slide.size = size
		_place(slide, float(slide.get_meta("age", 0.0)))
	_motes.position = size * 0.5
	_motes.emission_rect_extents = size * 0.55


func _place(slide: TextureRect, age: float) -> void:
	var k := age / (HOLD + FADE)
	var way: float = slide.get_meta("way", 1.0)
	var grow := 1.0 + ZOOM * (k if way > 0.0 else 1.0 - k)
	slide.pivot_offset = size * 0.5
	slide.scale = Vector2.ONE * (grow + 0.015)
	slide.position = Vector2((k - 0.5) * 14.0 * way, 0.0)


func _draw_shade() -> void:
	var w := _shade.size.x
	var h := _shade.size.y
	var clear := Color(Ink.INK, 0.0)
	# From the left, under the menu's slab, and from below, under the buttons.
	_shade.draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(w * 0.55, 0), Vector2(w * 0.55, h), Vector2(0, h)]),
		PackedColorArray([Color(Ink.INK, 0.72), clear, clear, Color(Ink.INK, 0.72)]))
	_shade.draw_polygon(PackedVector2Array([Vector2(0, h * 0.55), Vector2(w, h * 0.55), Vector2(w, h), Vector2(0, h)]),
		PackedColorArray([clear, clear, Color(Ink.INK, 0.78), Color(Ink.INK, 0.78)]))
	if _dim > 0.0:
		_shade.draw_rect(Rect2(Vector2.ZERO, _shade.size), Color(Ink.INK, _dim))
