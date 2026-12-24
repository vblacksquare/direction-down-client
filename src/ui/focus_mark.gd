class_name FocusMark
extends Control
## Where the keyboard or the gamepad stands: a torn frame of the ghostly blue around the focused control, gliding to
## it. Hidden while the mouse is used, which shows its own place.

var _rect := Rect2()
var _shown := false
var _alpha := 0.0
var keys := false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 90


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion or event is InputEventMouseButton:
		keys = false
	elif event is InputEventJoypadButton or event is InputEventKey \
			or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.5):
		keys = true


func _process(delta: float) -> void:
	var at := get_viewport().gui_get_focus_owner()
	_shown = keys and at != null and at.is_visible_in_tree() and not at is LineEdit
	_alpha = move_toward(_alpha, 1.0 if _shown else 0.0, delta * 8.0)
	if _shown:
		var target := at.get_global_rect().grow(5.0)
		# Inside a scrolled list the frame keeps to what is seen of it.
		var parent := at.get_parent()
		while parent:
			if parent is ScrollContainer:
				target = target.intersection((parent as Control).get_global_rect().grow(6.0))
				break
			parent = parent.get_parent()
		if _rect.size == Vector2.ZERO or Kit.calm:
			_rect = target
		else:
			var k := 1.0 - exp(-delta * 22.0)
			_rect = Rect2(_rect.position.lerp(target.position, k), _rect.size.lerp(target.size, k))
	queue_redraw()


func _draw() -> void:
	if _alpha <= 0.0 or _rect.size.x < 4.0 or _rect.size.y < 4.0:
		return
	var color := Color(UiStyle.spirit, _alpha)
	var item := get_canvas_item()
	var r := Rect2(_rect.position - global_position, _rect.size)
	Ink.paint_stroke(item, Rect2(r.position, Vector2(r.size.x, 4)), color, 0.0, 1.0, false, 5)
	Ink.paint_stroke(item, Rect2(Vector2(r.position.x, r.end.y - 4), Vector2(r.size.x, 4)), color, 0.0, 1.0, false, 6)
	for x: float in [r.position.x - 1.0, r.end.x - 3.0]:
		Ink.paint_slab(item, Rect2(x, r.position.y, 4, r.size.y), color, Vector2.ZERO, 1.2, 8)
