class_name Page
extends Control
## One of the client's pages. Built once and hidden while another is shown; refresh() fills its boxes anew when something changes, keeping the focus
## and the scrolled lists where they were.

## Frames until new controls have their places: the box sorts its own, then the scroll sorts the box.
const LAYOUT_FRAMES := 3

var app: App
var shell: Shell
## ScrollContainer -> {"at", "follow"}: where it has to stay while what was filled anew finds its places, and whether
## the focus was in sight there.
var _held: Dictionary = {}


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


## Each time the player comes to the page, after it is filled.
func opened() -> void:
	pass


## The catalogue of mods is being asked for, or nothing new was found in it.
func tell_checking() -> void:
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


## Fills `box` anew. The focused control of it is focused again (by its "key"), else the one that took its place. The
## list it is in stays where it was scrolled.
func refill(box: Node, fill: Callable) -> void:
	var scroll := _scroll_of(box)
	if scroll:
		_hold(scroll)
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


## A list from its top, also if it was filled anew just now.
func to_top(scroll: ScrollContainer) -> void:
	scroll.scroll_vertical = 0
	if _held.has(scroll):
		_held[scroll] = {"at": 0, "follow": false}


## New controls lie at the top of the list until it is laid out: the scroll would follow the focus there, and a list
## that is empty for a moment has nowhere to be scrolled to.
func _hold(scroll: ScrollContainer) -> void:
	if _held.has(scroll):
		return
	_held[scroll] = {"at": scroll.scroll_vertical, "follow": _sees_focus(scroll)}
	var follows := scroll.follow_focus
	scroll.follow_focus = false
	for frame in LAYOUT_FRAMES:
		if not is_inside_tree():
			break
		await get_tree().process_frame
		if not is_instance_valid(scroll):
			_held.erase(scroll)
			return
		scroll.scroll_vertical = _held[scroll].at
	scroll.follow_focus = follows
	var follow: bool = _held[scroll].follow
	_held.erase(scroll)
	# What the player was at may have moved, say a mod one place down. What was out of sight pulls nothing.
	if follow and _focus_in(scroll):
		scroll.ensure_control_visible(_focus_in(scroll))


func _focus_in(scroll: ScrollContainer) -> Control:
	var focus := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	return focus if focus and scroll.is_ancestor_of(focus) else null


func _sees_focus(scroll: ScrollContainer) -> bool:
	var focus := _focus_in(scroll)
	return focus != null and scroll.get_global_rect().intersects(focus.get_global_rect())


static func _scroll_of(box: Node) -> ScrollContainer:
	var at := box
	while at and not at is ScrollContainer:
		at = at.get_parent()
	return at


func _controls(box: Node) -> Array:
	var out: Array = []
	for child in box.get_children():
		if child is Control and (child as Control).focus_mode == Control.FOCUS_ALL \
				and not (child is BaseButton and (child as BaseButton).disabled):
			out.append(child)
		out.append_array(_controls(child))
	return out
