class_name InkBar
extends Control
## A download's brush stroke: the track, what is at hand already (dim), and what is done, running smoothly.

var value := 0.0:
	set(v):
		value = clampf(v, 0.0, 1.0)
var color := UiStyle.spirit
var paused := false
var _shown := -1.0
var _time := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(120, 14)


func _process(delta: float) -> void:
	_time += delta
	if _shown < 0.0 or Kit.calm:
		_shown = value
	else:
		_shown = lerpf(_shown, value, 1.0 - exp(-delta * 9.0))
	queue_redraw()


func _draw() -> void:
	var item := get_canvas_item()
	var rect := Rect2(Vector2(0, 2), Vector2(size.x, size.y - 4.0))
	Ink.paint_stroke(item, rect, UiStyle.track, 0.0, 1.0, false, 2)
	var fill := UiStyle.text_dim if paused else color
	Ink.paint_stroke(item, rect, fill, 0.0, maxf(_shown, 0.0), false, 4)
	if not paused and not Kit.calm and _shown > 0.02:
		# A light running over what is done.
		var at := fposmod(_time * 0.7, 1.4) - 0.2
		Ink.paint_stroke(item, rect, Color(1, 1, 1, 0.35), maxf(minf(at, _shown) - 0.08, 0.0),
			clampf(minf(at, _shown), 0.0, 1.0), false, 4)
