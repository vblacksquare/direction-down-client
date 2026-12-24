class_name InkBox
extends StyleBox
## A slab of ink (see Ink) as a style box, for buttons, panels and fields; or, with `underline`, only a brush
## stroke along the bottom.

# Exported, so that duplicate() keeps them.
@export var color := UiStyle.ink
@export var cut := Vector2.ZERO
@export var rough := 2.5
@export var seed := 0
@export var underline := false
## The slab is drawn this far in from the left: a gap that still belongs to the control (a scroll bar's).
@export var inset := 0.0


static func make(p_color: Color, margins: Vector2, p_cut: Vector2 = Vector2.ZERO, p_seed: int = 0) -> InkBox:
	var b := InkBox.new()
	b.color = p_color
	b.cut = p_cut
	b.seed = p_seed
	b.content_margin_left = margins.x
	b.content_margin_right = margins.x
	b.content_margin_top = margins.y
	b.content_margin_bottom = margins.y
	return b


static func line(p_color: Color, margins: Vector2) -> InkBox:
	var b := make(p_color, margins)
	b.underline = true
	return b


func _draw(to_canvas_item: RID, rect: Rect2) -> void:
	rect = rect.grow_side(SIDE_LEFT, -inset)
	if underline:
		Ink.paint_stroke(to_canvas_item, Rect2(rect.position + Vector2(4.0, rect.size.y - 4.0),
			Vector2(rect.size.x - 8.0, 5.0)), color, 0.0, 1.0, true, seed)
	else:
		Ink.paint_slab(to_canvas_item, rect, color, cut, rough, seed)
