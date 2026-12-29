class_name InkLoader
extends Control
## Something is on its way: three torn strokes of the accent that rise one after another. With the calm interface
## they stay in their places and only glow in turn.

const BARS := 3
const BAR := Vector2(9, 24)
const GAP := 8.0
## Seconds of one round, and those it takes to come into sight.
const ROUND := 1.1
const COME := 0.15

## Seconds before it is seen: what comes sooner needs no loader.
var delay := 0.0
## How long it has been there. One made in the place of another goes on with its time, so that nothing blinks.
var time := 0.0


func _init(p_delay: float = 0.0) -> void:
	delay = p_delay
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(BARS * BAR.x + (BARS - 1) * GAP, BAR.y + 12.0)


func _process(delta: float) -> void:
	time += delta
	queue_redraw()


func _draw() -> void:
	var seen := clampf((time - delay) / COME, 0.0, 1.0)
	if seen <= 0.0:
		return
	var from := (size - Vector2(custom_minimum_size.x, BAR.y)) * 0.5
	for i in BARS:
		# Each a little later than the one before it, with a rest after the last.
		var wave := maxf(sin((time / ROUND - i * 0.16) * TAU), 0.0)
		var at := from + Vector2(i * (BAR.x + GAP), 0.0 if Kit.calm else -6.0 * wave)
		Ink.paint_slab(get_canvas_item(), Rect2(at, BAR), Color(UiStyle.spirit, seen * lerpf(0.4, 1.0, wave)),
			Vector2(3, 3), 1.4, 20 + i)
