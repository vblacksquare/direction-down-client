class_name LiveBackground
extends Control
## The one moving picture behind every page, a loop out of the game: a hexapod hangs before the black hole.
## Motes float over it and ink darkens the side the text is on.

const VIDEO := preload("res://art/hex.ogv")
## Its first frame: what stands there before the video starts, and all there is for a player who wants no motion.
const STILL := preload("res://art/hex.jpg")

var _still: TextureRect
var _video: VideoStreamPlayer
var _motes: CPUParticles2D
var _shade: Control
## How much darker the whole picture is while a page of panels covers it.
var dim := 0.0
var _dim := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_still = TextureRect.new()
	_still.texture = STILL
	_still.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_still.stretch_mode = TextureRect.STRETCH_SCALE
	_still.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_still)
	_video = VideoStreamPlayer.new()
	_video.stream = VIDEO
	_video.loop = true
	_video.expand = true
	_video.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_video)
	_video.play()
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


func _process(delta: float) -> void:
	# Nothing is decoded for a window nobody sees.
	_video.paused = Kit.calm or get_window().mode == Window.MODE_MINIMIZED
	_video.visible = not Kit.calm
	_motes.emitting = not Kit.calm
	_motes.visible = not Kit.calm
	_dim = move_toward(_dim, dim, delta * 2.5)
	_shade.queue_redraw()


## Covers the window. What does not fit is cut on the left, the dark side: the hexapod is on the right.
func _fit() -> void:
	var picture := STILL.get_size()
	var cover := picture * maxf(size.x / picture.x, size.y / picture.y)
	var at := Vector2(size.x - cover.x, (size.y - cover.y) * 0.5)
	for node: Control in [_still, _video]:
		node.position = at
		node.size = cover
	_motes.position = size * 0.5
	_motes.emission_rect_extents = size * 0.55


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
