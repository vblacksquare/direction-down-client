class_name AlreadyOpen
extends Control
## All a second copy of the client shows: that one is open, and a button that ends this one.


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	UiTheme.install()
	TextScale.factor_value = float(Prefs.values.text_scale)
	UiTheme.apply()
	var back := ColorRect.new()
	back.color = UiStyle.ink
	add_child(back)
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var column := Kit.column(16)
	column.custom_minimum_size = Vector2(560, 0)
	column.add_child(Kit.caption(Kit.word("CL_ALREADY_HEAD"), 40))
	column.add_child(UiTheme.rule())
	column.add_child(Kit.wrapped(Kit.word("CL_ALREADY"), 18, Color(UiStyle.bone, 0.86)))
	var close := Kit.primary(Kit.word("CL_CLOSE"), get_tree().quit, 28)
	close.size_flags_horizontal = Control.SIZE_SHRINK_END
	column.add_child(close)
	center.add_child(Kit.slab(column, Vector4(34, 24, 34, 24), 0.98, 5))
	close.grab_focus.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_tree().quit()
