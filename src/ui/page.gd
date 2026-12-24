class_name Page
extends Control
## One of the client's pages. Built once; refresh() fills its boxes anew when something changes, keeping the focus
## where it was.

var app: App
var shell: Shell


func setup(p_app: App, p_shell: Shell) -> void:
	app = p_app
	shell = p_shell
	mouse_filter = Control.MOUSE_FILTER_PASS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	build()
	refresh()


func build() -> void:
	pass


func refresh() -> void:
	pass


## Every frame: progress and other things that move.
func tick(_delta: float) -> void:
	pass


## The control the keyboard or the gamepad starts on.
func first_focus() -> Control:
	return null


## What the right stick scrolls.
func stick_scroll() -> ScrollContainer:
	return null


## Esc or B: true if the page had something of its own to leave.
func back() -> bool:
	return false


func key(c: Control, name: String) -> Control:
	c.set_meta("key", name)
	return c


## Fills `box` anew. The focused control of it is focused again (by its "key"), else the one that took its place.
func refill(box: Node, fill: Callable) -> void:
	var had := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	var name := ""
	var at := -1
	if had and box.is_ancestor_of(had):
		name = str(had.get_meta("key", ""))
		at = _controls(box).find(had)
	Kit.clear(box)
	fill.call()
	if at < 0:
		return
	var found := _controls(box)
	var target: Control = null
	for c: Control in found:
		if name != "" and str(c.get_meta("key", "")) == name:
			target = c
			break
	if target == null and not found.is_empty():
		target = found[clampi(at, 0, found.size() - 1)]
	if target:
		target.grab_focus()
	else:
		var first := first_focus()
		if first:
			first.grab_focus()


func _controls(box: Node) -> Array:
	var out: Array = []
	for child in box.get_children():
		if child is Control and (child as Control).focus_mode == Control.FOCUS_ALL \
				and not (child is BaseButton and (child as BaseButton).disabled):
			out.append(child)
		out.append_array(_controls(child))
	return out
