class_name LogoTitle
extends Control
## The name of the game in the letters of its logo: cut corners like the mark's jaw, and the W of DOWN goes down in two
## fangs. Both words are as wide as the control. The client has a copy.

const TOP := Color("#e4f3fb")
const BOTTOM := Color("#ffe27a")
## Between two letters, and between the words, in thousandths of a letter's height (700) and of the width.
const GAP := 48.0
const LINE := 34.0
## Height of the whole for a width of 1.
const ASPECT := 0.624
## Letter -> its width, its outline, and the hole in it if it has one.
const LETTERS := {
	"D": [430.0, [0, 0, 310, 0, 430, 120, 430, 580, 310, 700, 0, 700],
		[150, 140, 250, 140, 280, 170, 280, 530, 250, 560, 150, 560]],
	"I": [150.0, [0, 0, 150, 0, 150, 700, 0, 700]],
	"R": [445.0, [0, 0, 320, 0, 430, 110, 430, 330, 350, 415, 445, 700, 285, 700, 205, 450, 150, 450, 150, 700, 0, 700],
		[150, 135, 250, 135, 280, 165, 280, 290, 250, 320, 150, 320]],
	"E": [370.0, [0, 0, 370, 0, 335, 140, 150, 140, 150, 280, 320, 280, 287, 410, 150, 410, 150, 560, 370, 560, 335, 700, 0, 700]],
	"C": [420.0, [120, 0, 420, 0, 385, 140, 180, 140, 150, 170, 150, 530, 180, 560, 420, 560, 385, 700, 120, 700, 0, 580, 0, 120]],
	"T": [410.0, [0, 0, 410, 0, 375, 140, 280, 140, 280, 700, 130, 700, 130, 140, 35, 140]],
	"O": [440.0, [120, 0, 320, 0, 440, 120, 440, 580, 320, 700, 120, 700, 0, 580, 0, 120],
		[180, 140, 260, 140, 290, 170, 290, 530, 260, 560, 180, 560, 150, 530, 150, 170]],
	"N": [450.0, [0, 0, 140, 0, 300, 350, 300, 0, 450, 0, 450, 700, 310, 700, 150, 350, 150, 700, 0, 700]],
	"W": [640.0, [0, 0, 155, 0, 205, 440, 265, 130, 375, 130, 435, 440, 485, 0, 640, 0, 545, 640, 442, 840, 372, 640,
		320, 400, 268, 640, 198, 840, 95, 640]],
}

## What shows through the holes of the letters: the colour behind them.
var behind := Color.BLACK
## How far each word is in, 0 to 1: the upper one rises, the lower one comes down.
var upper := 1.0:
	set(value):
		upper = value
		queue_redraw()
var lower := 1.0:
	set(value):
		lower = value
		queue_redraw()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var height := size.x * 700.0 / _width("DIRECTION")
	_word("DIRECTION", Vector2(0, (1.0 - upper) * size.x * 0.05), TOP, upper)
	_word("DOWN", Vector2(0, height + size.x * LINE / 1000.0 - (1.0 - lower) * size.x * 0.045), BOTTOM, lower)


static func _width(word: String) -> float:
	var out := -GAP
	for letter in word:
		out += LETTERS[letter][0] + GAP
	return out


func _word(word: String, at: Vector2, color: Color, share: float) -> void:
	if share <= 0.0:
		return
	var shown := behind.lerp(color, clampf(share, 0.0, 1.0))
	draw_set_transform(at, 0.0, Vector2.ONE * size.x / _width(word))
	var x := 0.0
	for letter in word:
		var shape: Array = LETTERS[letter]
		_fill(shape[1], x, shown)
		if shape.size() > 2:
			_fill(shape[2], x, behind)
		x += shape[0] + GAP


func _fill(numbers: Array, x: float, color: Color) -> void:
	var corners := PackedVector2Array()
	for i in range(0, numbers.size(), 2):
		corners.append(Vector2(x + numbers[i], numbers[i + 1]))
	draw_colored_polygon(corners, color)
	corners.append(corners[0])
	draw_polyline(corners, color, 2.0, true)
