class_name InkPanel
extends MarginContainer
## A slab of ink that holds other controls; without any it is only a background.

var color := UiStyle.ink
var cut := Vector2.ZERO
var rough := 3.0
var seed := 0
## How far the slab reaches past the control on each side (left, top, right, bottom): lets it run off the screen.
var bleed := Vector4.ZERO


func _init() -> void:
	# A theme type of its own: a stylebox "panel" of "InkPanel" replaces the slab of ink.
	theme_type_variation = "InkPanel"


## `margins`: left, top, right, bottom. `p_cut`: see Ink.slab().
static func make(margins: Vector4 = Vector4.ZERO, p_cut: Vector2 = Vector2.ZERO, p_seed: int = 0,
		p_bleed: Vector4 = Vector4.ZERO) -> InkPanel:
	var p := InkPanel.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.cut = p_cut
	p.seed = p_seed
	p.bleed = p_bleed
	p.add_theme_constant_override("margin_left", int(margins.x))
	p.add_theme_constant_override("margin_top", int(margins.y))
	p.add_theme_constant_override("margin_right", int(margins.z))
	p.add_theme_constant_override("margin_bottom", int(margins.w))
	return p


func _draw() -> void:
	var r := Rect2(-bleed.x, -bleed.y, size.x + bleed.x + bleed.z, size.y + bleed.y + bleed.w)
	if has_theme_stylebox("panel", "InkPanel"):
		draw_style_box(get_theme_stylebox("panel", "InkPanel"), r)
	else:
		Ink.paint_slab(get_canvas_item(), r, color, cut, rough, seed)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()
