class_name Dialog
extends Control
## A question over the page: a title, a few lines and two buttons. Esc and B answer "no".

var _yes: Button
var _no: Button


static func ask(parent: Control, title: String, body: String, yes: String, action: Callable,
		no: String = "") -> Dialog:
	var d := Dialog.new()
	parent.add_child(d)
	d.build(title, body, yes, action, no)
	return d


## The shade over the page and the panel in the middle; what goes into the panel is the column it returns.
func frame() -> VBoxContainer:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 60
	var shade := UiTheme.backdrop(0.74)
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var column := Kit.column(14)
	column.custom_minimum_size = Vector2(460, 0)
	var box := Kit.slab(column, Vector4(34, 24, 34, 24), 0.98, 5)
	center.add_child(box)
	Kit.appear(box, Vector2(0, 20))
	return column


func build(title: String, body: String, yes: String, action: Callable, no: String) -> void:
	var column := frame()
	column.add_child(Kit.caption(title, 34))
	column.add_child(UiTheme.rule())
	column.add_child(Kit.wrapped(body, 17, Color(UiStyle.bone, 0.86)))
	column.add_child(Kit.gap(4))
	var row := Kit.row(12)
	row.alignment = BoxContainer.ALIGNMENT_END
	_no = Kit.button(no if no != "" else Kit.word("CL_CANCEL"), close)
	_no.set_meta("back", true)
	row.add_child(_no)
	_yes = Kit.primary(yes, func() -> void:
		close()
		action.call(), 24)
	row.add_child(_yes)
	column.add_child(row)
	_no.grab_focus()


func close() -> void:
	var was := get_viewport().gui_get_focus_owner()
	if was and is_ancestor_of(was):
		was.release_focus()
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_no.pressed.emit()
