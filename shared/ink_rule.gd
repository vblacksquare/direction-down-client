class_name InkRule
extends Control
## A brush stroke across a page, under a heading.

var color := Color(UiStyle.bone, 0.4)
var seed := 0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(0, 5)
	resized.connect(queue_redraw)


func _draw() -> void:
	Ink.paint_stroke(get_canvas_item(), Rect2(Vector2.ZERO, size), color, 0.0, 1.0, true, seed)
