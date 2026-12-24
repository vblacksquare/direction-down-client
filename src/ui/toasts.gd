class_name Toasts
extends VBoxContainer
## Notes that come up in the corner and leave: what was done, what went wrong.

const LIFE := 6.0
const BAD_LIFE := 11.0
const MOST := 3


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 8)
	alignment = BoxContainer.ALIGNMENT_END
	z_index = 80


func say(words: String, kind: String) -> void:
	while get_child_count() >= MOST:
		var first := get_child(0)
		remove_child(first)
		first.queue_free()
	var color := UiStyle.spirit if kind == "good" else UiStyle.blood if kind == "bad" else UiStyle.bone
	var box := Kit.row(12)
	var mark := InkPanel.make()
	mark.color = color
	mark.rough = 1.5
	mark.custom_minimum_size = Vector2(5, 0)
	box.add_child(mark)
	var label := Kit.wrapped(words, 16)
	label.custom_minimum_size = Vector2(330, 0)
	box.add_child(label)
	var toast := Kit.slab(box, Vector4(14, 10, 18, 10), 0.97, 9)
	toast.size_flags_horizontal = Control.SIZE_SHRINK_END
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(toast)
	Kit.appear(toast)
	var tween := toast.create_tween()
	tween.tween_interval(BAD_LIFE if kind == "bad" else LIFE)
	tween.tween_property(toast, "modulate:a", 0.0, 0.4)
	tween.tween_callback(toast.queue_free)
