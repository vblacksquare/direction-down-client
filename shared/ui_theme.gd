class_name UiTheme
## Look of every menu and panel, in the HUD's style (see Ink): no frames, slabs of ink with torn edges, a heavy
## leaning face for headings and buttons. What the mouse is on turns to the accent with ink text; the focus is a
## stroke of it under. Installed into Godot's default theme at start, so all controls get it without
## overrides of their own.

static var installed := false


static func install() -> void:
	if installed:
		return
	installed = true
	apply()


## Puts the look into Godot's default theme, anew after UiStyle has changed. The mods restyle it in "ui.theme".
static func apply() -> void:
	var t := ThemeDB.get_default_theme()
	t.default_font = HudStyle.font(400)
	t.default_font_size = TextScale.px(17)
	# The slabs of the HUD (InkPanel) are a type of their own: a stylebox "panel" a mod gives them replaces the ink.
	t.set_type_variation("InkPanel", "MarginContainer")

	for type in ["Label", "LineEdit", "TooltipLabel", "CheckButton", "CheckBox"]:
		t.set_font("font", type, HudStyle.font(400))
	t.set_color("font_color", "Label", UiStyle.text)

	var pad := Vector2(18, 6)
	var lean := Vector2(6, 6)
	var focus := InkBox.line(UiStyle.spirit, pad)
	for type in ["Button", "OptionButton"]:
		t.set_font("font", type, HudStyle.display())
		t.set_font_size("font_size", type, TextScale.px(22))
		t.set_stylebox("normal", type, InkBox.make(UiStyle.raised, pad, lean, 1))
		t.set_stylebox("hover", type, InkBox.make(UiStyle.spirit, pad, lean, 1))
		t.set_stylebox("pressed", type, InkBox.make(UiStyle.spirit, pad, lean, 1))
		t.set_stylebox("hover_pressed", type, InkBox.make(UiStyle.spirit, pad, lean, 1))
		t.set_stylebox("disabled", type, InkBox.make(Color(UiStyle.raised, 0.5), pad, lean, 1))
		t.set_stylebox("focus", type, focus)
		_font_colors(t, type, UiStyle.text, UiStyle.ink)
		t.set_color("font_disabled_color", type, Color(UiStyle.text, 0.3))

	# Toggles: no box of their own, a drawn switch.
	for type in ["CheckButton", "CheckBox"]:
		for s in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			t.set_stylebox(s, type, StyleBoxEmpty.new())
		t.set_stylebox("focus", type, InkBox.line(UiStyle.spirit, Vector2.ZERO))
		_font_colors(t, type, UiStyle.text, UiStyle.text)
	t.set_icon("checked", "CheckButton", _switch(true))
	t.set_icon("unchecked", "CheckButton", _switch(false))
	t.set_icon("checked", "CheckBox", _square(true))
	t.set_icon("unchecked", "CheckBox", _square(false))

	# Text fields.
	t.set_stylebox("normal", "LineEdit", InkBox.make(UiStyle.raised, Vector2(12, 6), Vector2.ZERO, 2))
	t.set_stylebox("focus", "LineEdit", InkBox.line(UiStyle.spirit, Vector2(12, 6)))
	t.set_stylebox("read_only", "LineEdit", InkBox.make(Color(UiStyle.raised, 0.5), Vector2(12, 6), Vector2.ZERO, 2))
	t.set_color("font_color", "LineEdit", UiStyle.text)
	t.set_color("font_placeholder_color", "LineEdit", UiStyle.text_dim)
	t.set_color("caret_color", "LineEdit", UiStyle.spirit)
	t.set_color("selection_color", "LineEdit", Color(UiStyle.spirit, 0.3))

	# Sliders: a stroke, bone where it is filled.
	t.set_stylebox("slider", "HSlider", InkBox.make(UiStyle.track, Vector2(0, 4), Vector2.ZERO, 3))
	t.set_stylebox("grabber_area", "HSlider", InkBox.make(UiStyle.spirit, Vector2(0, 4), Vector2.ZERO, 3))
	t.set_stylebox("grabber_area_highlight", "HSlider", InkBox.make(UiStyle.spirit, Vector2(0, 4), Vector2.ZERO, 3))
	t.set_icon("grabber", "HSlider", _grabber(UiStyle.bone))
	t.set_icon("grabber_highlight", "HSlider", _grabber(UiStyle.spirit))

	# A thin bar with a gap between it and the list.
	t.set_stylebox("scroll", "VScrollBar", _bar(Color(UiStyle.text, 0.08)))
	t.set_stylebox("grabber", "VScrollBar", _bar(Color(UiStyle.text, 0.4)))
	t.set_stylebox("grabber_highlight", "VScrollBar", _bar(UiStyle.text))
	t.set_stylebox("grabber_pressed", "VScrollBar", _bar(UiStyle.spirit))

	# The lists that drop from an OptionButton.
	t.set_stylebox("panel", "PopupMenu", InkBox.make(UiStyle.ink, Vector2(6, 8), Vector2(4, 4), 6))
	t.set_stylebox("hover", "PopupMenu", InkBox.make(UiStyle.spirit, Vector2(6, 0), Vector2(4, 4), 9))
	t.set_stylebox("separator", "PopupMenu", InkBox.line(Color(UiStyle.bone, 0.3), Vector2.ZERO))
	t.set_font("font", "PopupMenu", HudStyle.font(400))
	t.set_font_size("font_size", "PopupMenu", TextScale.px(16))
	t.set_color("font_color", "PopupMenu", UiStyle.text)
	t.set_color("font_hover_color", "PopupMenu", UiStyle.ink)
	t.set_color("font_disabled_color", "PopupMenu", Color(UiStyle.text, 0.35))
	t.set_constant("v_separation", "PopupMenu", 8)
	t.set_constant("item_start_padding", "PopupMenu", 10)
	t.set_constant("item_end_padding", "PopupMenu", 10)

	# Panels and tooltips.
	t.set_stylebox("panel", "PanelContainer", InkBox.make(UiStyle.ink, Vector2(28, 20), Vector2(14, 0), 4))
	t.set_stylebox("panel", "TooltipPanel", InkBox.make(UiStyle.ink, Vector2(14, 8), Vector2(4, 4), 5))
	t.set_color("font_color", "TooltipLabel", UiStyle.text)

	# Rich text: bold and italic faces of the same family.
	t.set_font("normal_font", "RichTextLabel", HudStyle.font(400))
	t.set_font("bold_font", "RichTextLabel", HudStyle.font(700))
	var italic := FontVariation.new()
	italic.base_font = HudStyle.font(400)
	italic.variation_transform = Transform2D(Vector2(1, 0), Vector2(0.2, 1), Vector2.ZERO)
	t.set_font("italics_font", "RichTextLabel", italic)
	t.set_color("default_color", "RichTextLabel", UiStyle.text)
	Hooks.emit("ui.theme", {"theme": t})


static func _bar(color: Color) -> InkBox:
	var box := InkBox.make(color, Vector2.ZERO)
	box.content_margin_left = 12.0
	box.content_margin_right = 0.0
	box.inset = 7.0
	return box


## A heading: upper case, the display face.
static func heading(text: String, size: int = 24) -> Label:
	var l := HudStyle.caption(size)
	l.text = text.to_upper()
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	return l


## Makes a button the main one of its page: a slab of the accent, ink text; bone under the mouse.
static func primary(b: Button) -> void:
	var pad := Vector2(18, 6)
	var lean := Vector2(8, 10)
	b.add_theme_stylebox_override("normal", InkBox.make(UiStyle.spirit, pad, lean, 6))
	b.add_theme_stylebox_override("hover", InkBox.make(UiStyle.bone, pad, lean, 6))
	b.add_theme_stylebox_override("pressed", InkBox.make(UiStyle.bone, pad, lean, 6))
	b.add_theme_stylebox_override("disabled", InkBox.make(Color(UiStyle.spirit, 0.3), pad, lean, 6))
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(state, UiStyle.ink)
	b.add_theme_color_override("font_disabled_color", UiStyle.text)


## An entry of a menu's list: only large text until the mouse is on it.
static func entry(b: Button, size: int = 30) -> void:
	b.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	var pad := InkBox.make(UiStyle.bone, Vector2(18, 0))
	for side in 4:
		(b.get_theme_stylebox("normal") as StyleBox).set_content_margin(side, pad.get_content_margin(side))
	b.add_theme_font_size_override("font_size", size)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.set_meta("entry", true)  # grows from its left edge (UiMotion)
	# No taller under the mouse than without it: a list of entries stays as low as its text.
	for state: String in ["hover", "pressed", "hover_pressed", "disabled", "focus"]:
		b.remove_theme_stylebox_override(state)
		var flat := b.get_theme_stylebox(state).duplicate() as StyleBox
		flat.content_margin_top = 0.0
		flat.content_margin_bottom = 0.0
		b.add_theme_stylebox_override(state, flat)


## A button that holds labels of its own: stays dark, so they stay readable; a stroke marks the chosen one.
static func card(b: Button) -> void:
	for state in ["normal", "hover", "disabled", "pressed", "hover_pressed"]:
		var lit: bool = state != "normal" and state != "disabled"
		b.add_theme_stylebox_override(state, InkBox.make(UiStyle.raised.lightened(0.08) if lit else UiStyle.raised,
			Vector2.ZERO, Vector2(10, 10), 7))


## Turns an entry() back into an ordinary button, for primary() to dress.
static func unentry(b: Button) -> void:
	b.remove_meta("entry")
	for state: String in ["normal", "hover", "pressed", "disabled", "font_color", "font_hover_color",
			"font_pressed_color", "font_hover_pressed_color", "font_focus_color", "font_disabled_color"]:
		b.remove_theme_stylebox_override(state)
		b.remove_theme_color_override(state)


## A brush stroke under a heading.
static func rule() -> InkRule:
	return InkRule.new()


## Darkens the whole screen behind a menu and keeps clicks from reaching it.
static func backdrop(tint: float = 0.55) -> ColorRect:
	var r := ColorRect.new()
	r.color = Color(UiStyle.ink, tint)
	r.mouse_filter = Control.MOUSE_FILTER_STOP
	return r


static func _font_colors(t: Theme, type: String, normal: Color, lit: Color) -> void:
	for state in ["font_color", "font_focus_color"]:
		t.set_color(state, type, normal)
	for state in ["font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		t.set_color(state, type, lit)


static func _grabber(c: Color) -> ImageTexture:
	return Ink.texture(Vector2i(14, 22), [[Ink.slab(Vector2(12, 20), Vector2(5, 5), 1.5, 3), Vector2(1, 1), c]])


## A switch: a torn track with a knob, ghostly and to the right when on.
static func _switch(on: bool) -> ImageTexture:
	return Ink.texture(Vector2i(46, 24), [
		[Ink.slab(Vector2(44, 14), Vector2(4, 4), 1.5, 8), Vector2(1, 5), Color(UiStyle.spirit, 0.35) if on else UiStyle.track],
		[Ink.slab(Vector2(18, 20), Vector2(5, 5), 1.5, 9), Vector2(26 if on else 2, 2), UiStyle.spirit if on else UiStyle.text_dim]])


static func _square(on: bool) -> ImageTexture:
	var parts := [[Ink.slab(Vector2(20, 20), Vector2(3, 3), 1.5, 10), Vector2(1, 1), Color(UiStyle.text, 0.25)]]
	if on:
		parts.append([Ink.slab(Vector2(13, 13), Vector2(2, 2), 1.5, 11), Vector2(4.5, 4.5), UiStyle.spirit])
	return Ink.texture(Vector2i(22, 22), parts)
