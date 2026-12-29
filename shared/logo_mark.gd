class_name LogoMark
extends Control
## The mark of the game: the Pillar's maw, whose lower jaw is an arrow down, with his two uneven eyes. Drawn from the
## same corners as icon.svg, so it is sharp at any size and its parts move: `jaw` and the eyes. The client has a copy.
## The lips end in one point on each side, the corner of the mouth, which stays put: the jaw opens between the corners,
## the more the nearer to its chin. Lengths are thousandths of the mark's side.

const INK := Color("#0a0d13")
const LIGHT := Color("#8ba3c7")
const STONE := Color("#5f7394")
const SHADE := Color("#435069")
const TOOTH := Color("#e4f3fb")
const TOOTH_SHADE := Color("#a9bfd0")
const EYE := Color("#ffe27a")
## `jaw` with the teeth clenched.
const CLENCHED := -105.0

## Where the two lips of the left side end, and meet.
const CORNER := Vector2(55, 412)
const LIP: PackedVector2Array = [CORNER, Vector2(330, 270), Vector2(500, 330), Vector2(500, 405), Vector2(340, 350),
	Vector2(150, 428)]
## The lower jaw at rest: the corner, its bend, the two points of the chin and its heel.
const JAW: PackedVector2Array = [CORNER, Vector2(170, 530), Vector2(500, 835), Vector2(500, 965), Vector2(85, 590)]
## How much of `jaw` its bend takes; the chin takes all of it, the corner none.
const BEND := 0.75
## The dark of the mouth under the upper lip, from the left corner to the right one.
const MOUTH_TOP: PackedVector2Array = [CORNER, Vector2(150, 424), Vector2(340, 346), Vector2(500, 401), Vector2(660, 346),
	Vector2(850, 424), Vector2(945, 412)]
## Teeth of the left half (the right one mirrors them): the middle of the root, its width, the length.
const UPPER: Array[Vector4] = [Vector4(190, 372, 110, 130), Vector4(345, 340, 130, 230), Vector4(500, 365, 150, 330)]
const LOWER: Array[Vector4] = [Vector4(268, 642, 95, 170), Vector4(422, 779, 95, 205)]
## The eyes: the middle, how large, and the lid, a line from its left to its right: what is above it is cut off.
const EYES := [[Vector2(352, 168), 100.0, Vector2(240, 70), Vector2(480, 190)],
	[Vector2(632, 206), 54.0, Vector2(570, 212), Vector2(700, 150)]]

## How far the lower jaw is from where it rests: negative is up, CLENCHED is shut, positive wider open.
var jaw := 0.0:
	set(value):
		jaw = value
		queue_redraw()
## How open each eye is, 0 to 1; past 1 for a moment is fine.
var big_eye := 1.0:
	set(value):
		big_eye = value
		queue_redraw()
var small_eye := 1.0:
	set(value):
		small_eye = value
		queue_redraw()
## Where the pupils look, from the middle of the big eye; the small one follows in its own measure.
var look := Vector2.ZERO:
	set(value):
		look = value
		queue_redraw()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var side := minf(size.x, size.y)
	draw_set_transform((size - Vector2.ONE * side) * 0.5, 0.0, Vector2.ONE * side / 1000.0)
	_fill(mouth_shape(jaw), INK)
	var lean := _lean(jaw)
	for tooth in LOWER:
		var root := Vector2(tooth.x, tooth.y + jaw * _share(tooth.x))
		_tooth(root, tooth.z, -tooth.w, lean)
		_tooth(Vector2(1000.0 - root.x, root.y), tooth.z, -tooth.w, -lean)
	for tooth in UPPER:
		_tooth(Vector2(tooth.x, tooth.y), tooth.z, tooth.w, 0.0)
		if tooth.x < 500.0:
			_tooth(Vector2(1000.0 - tooth.x, tooth.y), tooth.z, tooth.w, 0.0)
	var lower := jaw_shape(jaw)
	_fill(lower, STONE)
	_fill(_mirrored(lower), SHADE)
	_fill(LIP, LIGHT)
	_fill(_mirrored(LIP), STONE)
	_eye(EYES[0], big_eye)
	_eye(EYES[1], small_eye)


## The left half of the lower jaw at this opening.
static func jaw_shape(open: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for point in JAW:
		out.append(point + Vector2(0, open * _share(point.x)))
	return out


## The dark between the lips at this opening.
static func mouth_shape(open: float) -> PackedVector2Array:
	var out := MOUTH_TOP.duplicate()
	var lower := jaw_shape(open)
	# A little under the jaw, so that nothing shows between them.
	var bend := lower[1] + Vector2(0, 4)
	out.append_array([Vector2(1000.0 - bend.x, bend.y), lower[2] + Vector2(0, 4), bend])
	return out


## How much of the jaw's movement the jaw makes at `x`.
static func _share(x: float) -> float:
	var at := minf(x, 1000.0 - x)
	if at < JAW[1].x:
		return BEND * clampf((at - CORNER.x) / (JAW[1].x - CORNER.x), 0.0, 1.0)
	return lerpf(BEND, 1.0, (at - JAW[1].x) / (JAW[2].x - JAW[1].x))


## How far the root of a lower tooth falls for its width: as the jaw does, between its bend and its chin.
static func _lean(open: float) -> float:
	var lower := jaw_shape(open)
	return (lower[2].y - lower[1].y) / (lower[2].x - lower[1].x)


## `length` below zero points up; `lean` is how much the root falls for its width.
func _tooth(root: Vector2, width: float, length: float, lean: float) -> void:
	var half := Vector2(width * 0.5, width * 0.5 * lean)
	var tip := root + Vector2(0, length)
	_fill([root - half, root + half, tip], TOOTH)
	_fill([root + half * 0.2, root + half, tip], TOOTH_SHADE)


func _eye(eye: Array, open: float) -> void:
	if open <= 0.02:
		return
	var middle: Vector2 = eye[0]
	var radius: float = eye[1]
	var ball := PackedVector2Array()
	for i in 8:
		ball.append(middle + Vector2.from_angle(PI / 8.0 + i * PI / 4.0) * radius)
	var pupil: PackedVector2Array = [middle + Vector2(0, -0.62) * radius, middle + Vector2(0.27, 0.08) * radius,
		middle + Vector2(0, 0.7) * radius, middle + Vector2(-0.27, 0.08) * radius]
	# It opens from its lower rim up.
	var rim := middle.y + radius * 0.5
	_fill(_squeezed(_under(ball, eye[2], eye[3]), rim, open), EYE)
	var shift := look * radius / EYES[0][1]
	_fill(_squeezed(_under(_moved(pupil, shift), eye[2], eye[3]), rim, open), INK)


func _fill(corners: PackedVector2Array, color: Color) -> void:
	draw_colored_polygon(corners, color)
	# Smooth edges, and no hairline between two halves.
	var edge := corners.duplicate()
	edge.append(corners[0])
	draw_polyline(edge, color, 2.0, true)


static func _mirrored(corners: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for corner in corners:
		out.append(Vector2(1000.0 - corner.x, corner.y))
	return out


static func _moved(corners: PackedVector2Array, by: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for corner in corners:
		out.append(corner + by)
	return out


static func _squeezed(corners: PackedVector2Array, around: float, share: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for corner in corners:
		out.append(Vector2(corner.x, around + (corner.y - around) * share))
	return out


## What is left of a shape below the line from `left` to `right`.
static func _under(corners: PackedVector2Array, left: Vector2, right: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in corners.size():
		var a := corners[i]
		var b := corners[(i + 1) % corners.size()]
		var from := (right - left).cross(a - left)
		var to := (right - left).cross(b - left)
		if from >= 0.0:
			out.append(a)
		if from * to < 0.0:
			out.append(a.lerp(b, from / (from - to)))
	return out
