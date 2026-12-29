class_name Kit
## The client's widgets, all in the game's look (UiTheme, Ink): labels, the few kinds of button, chips, slabs,
## and how sizes, dates and release notes are written.

const EASE := 0.16

## Set by the settings: no sliding, zooming or drifting.
static var calm := false


static func word(key: String) -> String:
	return String(TranslationServer.translate(key))


static func text(value: String, size: int = 16, color: Color = UiStyle.bone, weight: int = 400) -> Label:
	var l := HudStyle.label(TextScale.px(size), weight, color)
	l.text = value
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func wrapped(value: String, size: int = 16, color: Color = UiStyle.bone) -> Label:
	var l := text(value, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


## The heavy leaning face, upper case.
static func caption(value: String, size: int = 28, color: Color = UiStyle.bone) -> Label:
	var l := HudStyle.caption(TextScale.px(size), color)
	l.text = value.to_upper()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func button(value: String, action: Callable, size: int = 22) -> Button:
	var b := Button.new()
	b.text = value.to_upper()
	b.add_theme_font_size_override("font_size", TextScale.px(size))
	b.pressed.connect(action)
	return b


## The one thing the page is for: a slab of bone.
static func primary(value: String, action: Callable, size: int = 30) -> Button:
	var b := button(value, action, size)
	UiTheme.primary(b)
	b.custom_minimum_size = Vector2(0, 52)
	return b


## A quiet one, only text until it is pointed at.
static func quiet(value: String, action: Callable, size: int = 20) -> Button:
	var b := button(value, action, size)
	UiTheme.entry(b, TextScale.px(size))
	for state in ["font_color", "font_focus_color"]:
		b.add_theme_color_override(state, UiStyle.text_dim)
	return b


## A button that holds things of its own. Its place in the list is marked by its page and by FocusMark.
static func card(b: Button) -> void:
	UiTheme.card(b)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


## A toggle among others: filled with the accent while it is the chosen one.
static func chip(value: String, on: bool, action: Callable, size: int = 18) -> Button:
	var b := button(value, action, size)
	b.toggle_mode = true
	b.button_pressed = on
	var pad := Vector2(12, 2)
	b.add_theme_stylebox_override("normal", InkBox.make(Color(UiStyle.raised, 0.9), pad, Vector2(4, 4), 11))
	b.add_theme_stylebox_override("hover", InkBox.make(UiStyle.bone, pad, Vector2(4, 4), 11))
	b.add_theme_stylebox_override("pressed", InkBox.make(UiStyle.spirit, pad, Vector2(4, 4), 11))
	b.add_theme_stylebox_override("hover_pressed", InkBox.make(UiStyle.spirit, pad, Vector2(4, 4), 11))
	return b


## A small word on a slab of its own: "test", "installed".
static func tag(value: String, color: Color = UiStyle.raised, ink: Color = UiStyle.bone) -> PanelContainer:
	var box := PanelContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_stylebox_override("panel", InkBox.make(color, Vector2(8, 0), Vector2(3, 3), 12))
	var l := caption(value, 15, ink)
	l.add_theme_constant_override("shadow_outline_size", 0)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
	box.add_child(l)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return box


static func row(separation: int = 10) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", separation)
	box.mouse_filter = Control.MOUSE_FILTER_PASS
	return box


static func column(separation: int = 8) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", separation)
	box.mouse_filter = Control.MOUSE_FILTER_PASS
	return box


static func gap(height: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, height)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func spacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## A slab of ink holding `content`, with these margins.
static func slab(content: Control, margins: Vector4 = Vector4(22, 16, 22, 16), alpha: float = 0.94,
		seed_value: int = 3) -> InkPanel:
	var p := InkPanel.make(margins, Vector2(8, 8), seed_value)
	p.color = Color(UiStyle.ink, alpha)
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	p.add_child(content)
	return p


## Words that would lie straight on the background picture: on a strip of ink as wide as they are, at most `most`.
static func strip(value: String, size: int = 15, color: Color = Color(UiStyle.bone, 0.9),
		most: float = 760.0) -> InkPanel:
	var label := wrapped("", size, color)
	label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var holder := slab(label, Vector4(12, 3, 16, 3), 0.82, 5)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	holder.set_meta("most", most)
	restrip(holder, value, color)
	return holder


## New words for a strip; with none it is not there.
static func restrip(holder: InkPanel, value: String, color: Color) -> void:
	var label: Label = holder.get_child(0)
	label.text = value
	label.add_theme_color_override("font_color", color)
	var wide := label.get_theme_font("font").get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1,
		label.get_theme_font_size("font_size")).x
	label.custom_minimum_size.x = minf(ceilf(wide) + 4.0, float(holder.get_meta("most")))
	holder.visible = value != ""


static func scroll(content: Control) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.follow_focus = true
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_bottom", 6)
	margin.add_child(content)
	s.add_child(margin)
	return s


## Empties a box before it is filled again.
static func clear(box: Node) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()


## Fades and slides a page or a part of it in; null if nothing is to move.
static func appear(c: Control, from: Vector2 = Vector2(28, 0), delay: float = 0.0) -> Tween:
	if calm or not c.is_inside_tree():
		return null
	c.modulate.a = 0.0
	var home := c.position
	var tween := c.create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(c, "modulate:a", 1.0, 0.22).set_delay(delay)
	if not c.get_parent() is Container:
		c.position = home + from
		tween.tween_property(c, "position", home, 0.3).set_delay(delay)
	return tween


# --- Words --------------------------------------------------------------------

## "312 МБ", "1,4 ГБ".
static func bytes(n: int) -> String:
	if n >= 1 << 30:
		return _number(n / float(1 << 30), 2) + " " + word("CL_GB")
	if n >= 1 << 20:
		return _number(n / float(1 << 20), 1 if n < 100 << 20 else 0) + " " + word("CL_MB")
	return str(maxi(n / 1024, 1 if n > 0 else 0)) + " " + word("CL_KB")


static func duration(seconds: float) -> String:
	var s := maxi(int(seconds), 0)
	if s >= 3600:
		return "%d:%02d:%02d" % [s / 3600, s / 60 % 60, s % 60]
	return "%d:%02d" % [s / 60, s % 60]


static func _number(x: float, decimals: int) -> String:
	var out := "%.*f" % [decimals, x]
	if "." in out:
		out = out.rstrip("0").rstrip(".")
	return out.replace(".", ",") if TranslationServer.get_locale().begins_with("ru") else out


## "24 декабря 2026" from "2026-12-24".
static func date(iso: String) -> String:
	var parts := iso.left(10).split("-")
	if parts.size() != 3 or int(parts[1]) < 1 or int(parts[1]) > 12:
		return iso
	return word("CL_DATE") % [int(parts[2]), word("CL_MONTH_%d" % int(parts[1])), int(parts[0])]


## Release notes: a little of Markdown (headings, lists, bold) as BBCode, the rest as written.
static func notes(source: String, title: String = "") -> String:
	var out := PackedStringArray()
	var bold := RegEx.create_from_string("\\*\\*(.+?)\\*\\*")
	var link := RegEx.create_from_string("\\[([^\\]]*)\\]\\(([^)]*)\\)")
	var lines := source.replace("\r", "").strip_edges().split("\n")
	if lines.size() > 0 and title != "" and lines[0].begins_with("#") and lines[0].lstrip("# ") == title:
		lines.remove_at(0)
	for line: String in lines:
		var plain := link.sub(line, "$1", true).replace("[", "[lb]")
		plain = bold.sub(plain, "[b]$1[/b]", true).strip_edges(false, true)
		if plain.begins_with("#"):
			out.append("[font_size=%d][b]%s[/b][/font_size]" % [TextScale.px(19), plain.lstrip("# ")])
		elif plain.begins_with("- ") or plain.begins_with("* "):
			out.append("[indent][color=#%s]•[/color]  %s[/indent]" % [UiStyle.spirit.to_html(false), plain.substr(2)])
		else:
			out.append(plain)
	return "\n".join(out).strip_edges()


static func rich(bbcode: String, size: int = 16) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.mouse_filter = Control.MOUSE_FILTER_PASS
	for key in ["normal_font_size", "bold_font_size"]:
		r.add_theme_font_size_override(key, TextScale.px(size))
	r.add_theme_color_override("default_color", Color(UiStyle.bone, 0.86))
	r.add_theme_constant_override("line_separation", 2)
	r.text = bbcode
	return r


## The words of an "ERR_X|a|b" of the core.
static func error_text(error: String) -> String:
	var parts := error.split("|")
	return message(parts[0], Array(parts.slice(1)))


static func message(key: String, args: Array) -> String:
	if key == "ERR_NO_SPACE" and args.size() == 2:
		args = [bytes(int(args[0])), bytes(int(args[1]))]
	var words := word(key)
	if args.is_empty() or "%" not in words:
		return words
	return words % args
