class_name HudStyle
## Look of the in-game HUD: a narrow font, colours, labels and item/ability icons.

## Side of the textures shape_of() makes, pixels.
const SHAPE_SIZE := 64
## Below this share of health the bar and the number turn to blood.
const LOW_HP := 0.3
## Gold of the labels in the world; the interface takes UiStyle.gold.
const GOLD := Color("#e8c56a")

## Fonts shipped with the game, if any, else a narrow system font, else Godot's default.
const FONT_FILES := {
	400: "res://assets/fonts/FiraSansCondensed-Regular.ttf",
	600: "res://assets/fonts/FiraSansCondensed-SemiBold.ttf",
	700: "res://assets/fonts/FiraSansCondensed-Bold.ttf",
}
## Sofia Sans Extra Condensed, a variable font: display() takes its heaviest weight.
const DISPLAY_FILE := "res://assets/fonts/SofiaSansExtraCondensed-Italic.ttf"
const SYSTEM_FONTS: PackedStringArray = [
	"Fira Sans Condensed", "Roboto Condensed", "Avenir Next Condensed", "Arial Narrow", "Liberation Sans Narrow",
]

static var _fonts: Dictionary = {}
static var _display: FontVariation
static var _icons: Dictionary = {}
## The icons that are pictures: texture -> true.
static var _pictures: Dictionary = {}
## Picture -> its shape_of().
static var _shapes: Dictionary = {}


static func font(weight: int = 400) -> Font:
	if _fonts.has(weight):
		return _fonts[weight]
	var f: Font = _mod_font({600: "semibold", 700: "bold"}.get(weight, "regular"))
	var file: String = FONT_FILES.get(weight, FONT_FILES[400])
	if f:
		pass
	elif ResourceLoader.exists(file):
		f = load(file)
	else:
		var sf := SystemFont.new()
		sf.font_names = SYSTEM_FONTS
		sf.font_weight = weight
		sf.font_stretch = 75
		f = sf
	_fonts[weight] = f
	return f


## The face of headings, buttons and numbers: heavy, narrow, leaning forward. Digits are equally wide, so
## timers don't shake. Running text stays in font().
static func display() -> Font:
	if _display == null:
		var ts := TextServerManager.get_primary_interface()
		_display = FontVariation.new()
		var own := _mod_font("display")
		_display.base_font = own if own else load(DISPLAY_FILE)
		_display.variation_opentype = {ts.name_to_tag("wght"): 900}
		_display.opentype_features = {ts.name_to_tag("tnum"): 1}
	return _display


## The mods have changed the faces: load them anew.
static func forget_fonts() -> void:
	_fonts.clear()
	_display = null


static func _mod_font(face: String) -> Font:
	var path := UiStyle.font_path(face)
	if path == "":
		return null
	if ResourceLoader.exists(path):
		return load(path)
	var f := FontFile.new()
	return f if f.load_dynamic_font(path) == OK else null


## A HUD label: narrow font and a soft shadow instead of a hard outline.
static func label(size: int, weight: int = 400, color: Color = UiStyle.bone) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", font(weight))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	shadow(l)
	return l


static func shadow(c: Control) -> void:
	c.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.75))
	c.add_theme_constant_override("shadow_offset_x", 0)
	c.add_theme_constant_override("shadow_offset_y", 1)
	c.add_theme_constant_override("shadow_outline_size", 4)


## What tells the variations of one ability apart (_varied_icon): muted, for our light is.
const STAR_WASHES: Array[Color] = [Color("#7f6bd6"), Color("#c9596b"), Color("#4fa79a"), Color("#c99a4e"), Color("#5b86d0")]
const STAR_SIGN := """<svg xmlns="http://www.w3.org/2000/svg" width="32" height="32"><path d="M16 1 L19.4 12.6 L31 16 L19.4 19.4 L16 31 L12.6 19.4 L1 16 L12.6 12.6 Z" fill="%s" stroke="#14101f" stroke-width="2"/></svg>"""


## A label in the display face. Set the text with .to_upper().
static func caption(size: int, color: Color = UiStyle.bone) -> Label:
	var l := label(size, 700, color)
	l.add_theme_font_override("font", display())
	return l


## The icon of an item or ability: icons/<id>.svg or .png in the folder of the mod that adds it. An SVG is a
## white sign the HUD tints; a PNG is a picture in its own colours (is_picture). Null when the mod has none.
static func icon(mod_id: String, id: String) -> Texture2D:
	var key := mod_id + "/" + id
	if _icons.has(key):
		return _icons[key]
	var tex: Texture2D = null
	var base := "res://mods/%s/icons/%s" % [mod_id, id]
	var svg := base + ".svg"
	if FileAccess.file_exists(svg):
		# Rasterised here at twice the drawn size, so it stays sharp.
		var img := Image.new()
		Perf.read(svg)
		if img.load_svg_from_string(FileAccess.get_file_as_string(svg), 2.5) == OK:
			tex = ImageTexture.create_from_image(img)
	if tex == null:
		if ModFiles.exists(svg):
			tex = ModFiles.texture(svg)
		elif ModFiles.exists(base + ".png"):
			var img := ModFiles.image(base + ".png")
			if img:
				# Drawn much smaller than painted: without these it would shimmer.
				img.generate_mipmaps()
				tex = ImageTexture.create_from_image(img)
				_pictures[tex] = true
	if tex == null:
		tex = _varied_icon(id)
	_icons[key] = tex
	return tex


## The icon of a variation of an inborn ability (ItemDef.variant_of) that has none of its own: that of the ability, faded
## and washed in the colour of this one of its variations, with the star in the corner.
static func _varied_icon(id: String) -> Texture2D:
	var def: ItemDef = Content.items.get(id)
	if def == null or def.variant_of == "":
		return null
	var root: ItemDef = Content.items.get(def.variant_of)
	var plain := icon(root.mod_id, root.id) if root else null
	if plain == null:
		return null
	var img := plain.get_image().duplicate() as Image
	img.clear_mipmaps()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var all := Rect2i(Vector2i.ZERO, img.get_size())
	var picture := is_picture(plain)
	if picture:
		var wash := Image.create_empty(all.size.x, all.size.y, false, Image.FORMAT_RGBA8)
		wash.fill(Color(STAR_WASHES[Content.variations(root.id).find(id) % STAR_WASHES.size()], 0.34))
		var under := img.duplicate() as Image
		img.adjust_bcs(1.05, 1.1, 0.3)
		img.blend_rect_mask(wash, under, all, Vector2i.ZERO)
	var star := Image.new()
	var side := all.size.x * 0.42
	if star.load_svg_from_string(STAR_SIGN % ("#f4ecff" if picture else "#ffffff"), side / 32.0) == OK:
		star.convert(Image.FORMAT_RGBA8)
		img.blend_rect(star, Rect2i(Vector2i.ZERO, star.get_size()), Vector2i(all.size.x - star.get_width(), 0))
	if picture:
		img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	if picture:
		_pictures[tex] = true
	return tex


## Whether an icon from icon() is a picture in its own colours, not to be tinted.
static func is_picture(tex: Texture2D) -> bool:
	return _pictures.has(tex)


## The bare shape of a picture in white, without its glow, to be tinted like a sign.
static func shape_of(tex: Texture2D) -> Texture2D:
	if not _shapes.has(tex):
		var img := tex.get_image()
		img.clear_mipmaps()
		img.convert(Image.FORMAT_RGBA8)
		img.resize(SHAPE_SIZE, SHAPE_SIZE, Image.INTERPOLATE_BILINEAR)
		for y in SHAPE_SIZE:
			for x in SHAPE_SIZE:
				img.set_pixel(x, y, Color(1.0, 1.0, 1.0, smoothstep(0.7, 0.95, img.get_pixel(x, y).a)))
		_shapes[tex] = ImageTexture.create_from_image(img)
	return _shapes[tex]


## Two letters for an item or ability without an icon: the first letters of its first two words.
static func monogram(name: String) -> String:
	var words := name.strip_edges().split(" ", false)
	var m := ""
	for w in words.slice(0, 2):
		m += w.substr(0, 1)
	return m.to_upper()
