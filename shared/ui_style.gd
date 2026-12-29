class_name UiStyle
## The colours and fonts the whole interface is drawn with, in one place. A mod changes them with api.ui_theme();
## the shared styles of Godot's controls with the hook "ui.theme" (UiTheme).

## Colours that follow "bone", "blood" or "spirit" unless a mod gives them their own.
const COLORS: PackedStringArray = [
	"ink", "bone", "spirit", "blood", "gold", "raised", "text", "text_dim", "dim", "track", "hp", "hp_trail",
	"barrier", "mana",
]
## Faces: running text in three weights, and the heavy one of headings, buttons and numbers.
const FONTS: PackedStringArray = ["regular", "semibold", "bold", "display"]

## Slabs, and text on a bone slab.
static var ink := Ink.INK
## Text, icons, health.
static var bone := Ink.BONE
## The accent: what is chosen, ready or in focus. Its name is from the time it was ghostly, and mods use it.
static var spirit := Ink.ACCENT
## Danger only.
static var blood := Ink.BLOOD
static var gold := Color("#e8c56a")
## A slab on top of a slab: fields, buttons, cards.
static var raised := Color("#1c1e25")
static var text := Ink.BONE
static var text_dim := Color(Ink.BONE, 0.6)
## Dim lines of the HUD.
static var dim := Color(Ink.BONE, 0.6)
## The empty part of a bar.
static var track := Color(Ink.BONE, 0.16)
static var hp := Ink.BONE
## Health just lost, still shown for a moment behind the bar.
static var hp_trail := Color(Ink.BLOOD, 0.85)
static var barrier := Ink.SPIRIT
static var mana := Ink.SPIRIT

## What the mods set: colour name -> Color, face -> path of a font file.
static var _colors: Dictionary = {}
static var _fonts: Dictionary = {}


## `colors`: name of COLORS -> Color; `fonts`: name of FONTS -> path of a font file. Later calls win.
static func change(colors: Dictionary, fonts: Dictionary = {}) -> void:
	_colors.merge(colors, true)
	_fonts.merge(fonts, true)
	_apply()


## Back to the game's own look.
static func reset() -> void:
	if _colors.is_empty() and _fonts.is_empty():
		return
	_colors.clear()
	_fonts.clear()
	_apply()


## After a setting that colours depend on has changed.
static func refresh() -> void:
	_apply()


## The font file a mod gave this face, or "".
static func font_path(face: String) -> String:
	return _fonts.get(face, "")


static func _apply() -> void:
	ink = _colors.get("ink", Ink.INK)
	bone = _colors.get("bone", Ink.BONE)
	spirit = _colors.get("spirit", Ink.ACCENT)
	blood = Access.danger(_colors.get("blood", Ink.BLOOD))
	gold = _colors.get("gold", Color("#e8c56a"))
	raised = _colors.get("raised", Color("#1c1e25"))
	text = _colors.get("text", bone)
	text_dim = _colors.get("text_dim", Color(bone, 0.6))
	dim = _colors.get("dim", Color(bone, 0.6))
	track = _colors.get("track", Color(bone, 0.16))
	hp = _colors.get("hp", bone)
	hp_trail = _colors.get("hp_trail", Color(blood, 0.85))
	# Ghostly unless a mod recolours the accent or them.
	barrier = _colors.get("barrier", _colors.get("spirit", Ink.SPIRIT))
	mana = _colors.get("mana", _colors.get("spirit", Ink.SPIRIT))
	HudStyle.forget_fonts()
	if UiTheme.installed:
		UiTheme.apply()
