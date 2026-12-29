class_name Ink
## The look shared by the HUD and the menus: slabs of black ink with torn edges and dry brush strokes, drawn
## as polygons. The colours are few and each has one meaning.

## Slabs, and text on a bone slab.
const INK := Color("#08090c")
## Text, icons, health: whatever is of flesh.
const BONE := Color("#ebe5d6")
## The interface's own colour, the yellow of the name in the logo: what is chosen, ready or in focus.
const ACCENT := Color("#ffe27a")
## The hero's ghostly matter only: mana, barrier, the cold light in the scenes.
const SPIRIT := Color("#b9f4ee")
## Danger only: low health, enemies, a lost signal.
const BLOOD := Color("#e0442f")

## Distance between the points of a torn edge, pixels.
const STEP := 6.0
const CACHE_LIMIT := 256

static var _shapes: Dictionary = {}


## A torn quad of this size. `cut` leans its sides: x is how far the left side's top (when positive) or bottom
## (when negative) is moved in, y the right side's bottom (positive) or top (negative). The same `seed` always
## tears the same way, so a slab that grows with its text does not flicker.
static func slab(size: Vector2, cut: Vector2 = Vector2.ZERO, rough: float = 3.0, seed: int = 0) -> PackedVector2Array:
	size = size.round()
	if size.x < 2.0 or size.y < 2.0:
		return PackedVector2Array()
	var key := [size, cut, rough, seed]
	if _shapes.has(key):
		return _shapes[key]
	# Never so slanted nor so rough that opposite sides could meet: such a polygon can't be drawn (a stripe a few
	# pixels wide, say).
	cut = cut.clampf(-size.x * 0.4, size.x * 0.4)
	var top := size.x - maxf(cut.x, 0.0) - maxf(-cut.y, 0.0)
	var bottom := size.x - maxf(-cut.x, 0.0) - maxf(cut.y, 0.0)
	rough = minf(rough, minf(minf(top, bottom), size.y) * 0.2)
	var corners := PackedVector2Array([
		Vector2(maxf(cut.x, 0.0), 0.0), Vector2(size.x - maxf(-cut.y, 0.0), 0.0),
		Vector2(size.x - maxf(cut.y, 0.0), size.y), Vector2(maxf(-cut.x, 0.0), size.y)])
	var out := PackedVector2Array()
	for e in 4:
		var a := corners[e]
		var b := corners[(e + 1) % 4]
		var n := maxi(ceili(a.distance_to(b) / STEP), 2)
		var normal := (b - a).normalized().orthogonal()
		for i in n:
			var calm := minf(minf(i, n - i) * 0.2, 1.0)  # near a corner the two edges must not cross
			out.append(a.lerp(b, float(i) / n) + normal * rough * calm * noise(seed * 7 + e, i))
	if _shapes.size() >= CACHE_LIMIT:
		_shapes.clear()
	_shapes[key] = out
	return out


## Draws a shape from slab() with its corner at `at`. Takes a RID, as style boxes only get that.
static func paint(item: RID, shape: PackedVector2Array, at: Vector2, color: Color) -> void:
	if shape.size() < 3 or color.a <= 0.0:
		return
	var points := Transform2D(0.0, at) * shape
	RenderingServer.canvas_item_add_polygon(item, points, PackedColorArray([color]))
	if color.a > 0.95:
		# Smooths the edge; on a see-through slab the line would show.
		points.append(points[0])
		RenderingServer.canvas_item_add_polyline(item, points, PackedColorArray([color]), 1.0, true)


static func paint_slab(item: RID, rect: Rect2, color: Color, cut: Vector2 = Vector2.ZERO, rough: float = 3.0,
		seed: int = 0) -> void:
	paint(item, slab(rect.size, cut, rough, seed), rect.position, color)


## A leaning brush stroke along `rect`, from `from` to `to` (0..1 of its length). Its edges stay put when the
## ends move, so it serves as a bar. `taper`: runs dry towards the right end of the whole stroke.
static func paint_stroke(item: RID, rect: Rect2, color: Color, from: float = 0.0, to: float = 1.0,
		taper: bool = false, seed: int = 0) -> void:
	var w := rect.size.x
	var h := rect.size.y
	var x0 := w * clampf(from, 0.0, 1.0)
	var x1 := w * clampf(to, 0.0, 1.0)
	if x1 - x0 < 1.0 or h <= 0.0 or color.a <= 0.0:
		return
	var xs := PackedFloat32Array([x0])
	var i := floori(x0 / STEP) + 1
	while i * STEP < x1 - 0.5:
		xs.append(i * STEP)
		i += 1
	xs.append(x1)
	var top := PackedVector2Array()
	var bottom := PackedVector2Array()
	for x in xs:
		var half := h * 0.5 * (1.0 - 0.75 * smoothstep(0.35, 1.0, x / w) if taper else 1.0)
		var y0 := h * 0.5 - half * (0.85 + 0.25 * _smooth_noise(seed * 7 + 5, x / STEP))
		var y1 := h * 0.5 + half * (0.85 + 0.25 * _smooth_noise(seed * 7 + 6, x / STEP))
		top.append(rect.position + Vector2(x + (h - y0) * 0.3, y0))
		bottom.append(rect.position + Vector2(x + (h - y1) * 0.3, y1))
	bottom.reverse()
	top.append_array(bottom)
	paint(item, top, Vector2.ZERO, color)


## A small picture of shapes, for the theme's icons. `parts`: [[shape, position, colour], ...], the last on top.
static func texture(size: Vector2i, parts: Array) -> ImageTexture:
	const SUB := [Vector2(0.25, 0.25), Vector2(0.75, 0.25), Vector2(0.25, 0.75), Vector2(0.75, 0.75)]
	var img := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	for part: Array in parts:
		var color: Color = part[2]
		for y in size.y:
			for x in size.x:
				var cover := 0.0
				for s: Vector2 in SUB:
					if Geometry2D.is_point_in_polygon(Vector2(x, y) + s - part[1], part[0]):
						cover += 0.25
				if cover > 0.0:
					img.set_pixel(x, y, img.get_pixel(x, y).blend(Color(color, color.a * cover)))
	return ImageTexture.create_from_image(img)


## -1..1, always the same for the same numbers.
static func noise(row: int, i: int) -> float:
	return float(hash(Vector2i(row, i)) % 2001) / 1000.0 - 1.0


static func _smooth_noise(row: int, x: float) -> float:
	var i := floori(x)
	return lerpf(noise(row, i), noise(row, i + 1), x - i)
