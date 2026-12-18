class_name UiKit
extends RefCounted
## Shared look for every screen: palette, Cairo font (Arabic + Latin),
## rounded styles and small factory helpers. Screens are built in code so the
## same layout adapts to any aspect ratio and to RTL (Arabic) automatically.

const BG_TOP := Color("#22184a")
const BG_BOTTOM := Color("#0b0918")
const SURFACE := Color(1, 1, 1, 0.07)
const SURFACE_STRONG := Color(1, 1, 1, 0.12)
const PRIMARY := Color("#7a3cff")
const ACCENT := Color("#ffb627")
const TEXT := Color("#f4f1ff")
const MUTED := Color("#a59fc4")
const GOOD := Color("#35d07f")
const WARN := Color("#ffb627")
const BAD := Color("#ff4d6d")

const AVATAR_COLORS: Array[Color] = [
	Color("#e8384f"), Color("#ff8a1f"), Color("#ffc928"), Color("#2fbf71"),
	Color("#19c6c0"), Color("#2f7cf6"), Color("#8a4dff"), Color("#ff4fa3"),
	Color("#8d6e63"), Color("#26a69a"), Color("#5c6bc0"), Color("#ec407a"),
]

static var _theme: Theme


static func theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	var font: FontFile = load("res://assets/fonts/Cairo.ttf")
	# Bundled emoji glyphs (chat reactions) so they render on every phone.
	var emoji: FontFile = load("res://assets/fonts/NotoEmoji-subset.ttf")
	if not font.fallbacks.has(emoji):
		font.fallbacks = [emoji]
	t.default_font = font
	t.default_font_size = 30
	t.set_color("font_color", "Label", TEXT)
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		t.set_stylebox(state, "Button", _button_style(PRIMARY, state))
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", TEXT)
	t.set_color("font_pressed_color", "Button", TEXT)
	t.set_color("font_disabled_color", "Button", Color(TEXT, 0.4))
	t.set_stylebox("normal", "LineEdit", style(Color(0, 0, 0, 0.35), 14, 2, Color(1, 1, 1, 0.15)))
	t.set_stylebox("focus", "LineEdit", style(Color(0, 0, 0, 0.35), 14, 2, ACCENT))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", MUTED)
	t.set_stylebox("panel", "PanelContainer", style(SURFACE, 24))
	t.set_stylebox("panel", "Panel", style(Color(0.05, 0.04, 0.12, 0.92), 28, 2, Color(1, 1, 1, 0.1)))
	t.set_stylebox("background", "ProgressBar", style(Color(1, 1, 1, 0.1), 8))
	t.set_stylebox("fill", "ProgressBar", style(ACCENT, 8))
	t.set_constant("separation", "HBoxContainer", 16)
	t.set_constant("separation", "VBoxContainer", 16)
	_theme = t
	return t


static func style(color: Color, radius: int = 18, border: int = 0, border_color: Color = Color.TRANSPARENT) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.set_border_width_all(border)
	s.border_color = border_color
	s.content_margin_left = 22
	s.content_margin_right = 22
	s.content_margin_top = 10
	s.content_margin_bottom = 10
	s.anti_aliasing = true
	return s


static func _button_style(base: Color, state: String) -> StyleBoxFlat:
	var c := base
	match state:
		"hover": c = base.lightened(0.12)
		"pressed": c = base.darkened(0.2)
		"disabled": c = Color(base.darkened(0.5), 0.6)
		"focus": return style(Color.TRANSPARENT, 18, 3, Color(1, 1, 1, 0.5))
	var s := style(c, 18)
	s.shadow_color = Color(0, 0, 0, 0.35)
	s.shadow_size = 6 if state != "pressed" else 2
	s.shadow_offset = Vector2(0, 3)
	return s


static func button(text: String, color: Color = PRIMARY, min_width: int = 0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_width, 84)
	if color != PRIMARY:
		for state in ["normal", "hover", "pressed", "disabled"]:
			b.add_theme_stylebox_override(state, _button_style(color, state))
		if color.a > 0.5 and color.get_luminance() > 0.6:
			for k in ["font_color", "font_hover_color", "font_pressed_color"]:
				b.add_theme_color_override(k, Color("#1b1430"))
	return b


static func label(text: String, size: int = 30, color: Color = TEXT, align: int = HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


static func vbox(sep: int = 16) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


static func hbox(sep: int = 16) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


static func card_panel(color: Color = SURFACE, radius: int = 24) -> PanelContainer:
	var p := PanelContainer.new()
	var s := style(color, radius)
	s.content_margin_left = 28
	s.content_margin_right = 28
	s.content_margin_top = 22
	s.content_margin_bottom = 22
	p.add_theme_stylebox_override("panel", s)
	return p


static func spacer(expand_h: bool = true, expand_v: bool = false) -> Control:
	var c := Control.new()
	if expand_h:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if expand_v:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c


## Root setup shared by all screens: theme, safe-area margins, RTL.
static func setup_screen(root: Control) -> MarginContainer:
	root.theme = theme()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.layout_direction = Control.LAYOUT_DIRECTION_RTL if GameSettings.is_rtl() else Control.LAYOUT_DIRECTION_LTR
	var bg := BackgroundView.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bg)
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	var safe := _safe_margins(root)
	m.add_theme_constant_override("margin_left", 48 + safe.x)
	m.add_theme_constant_override("margin_right", 48 + safe.y)
	m.add_theme_constant_override("margin_top", 32)
	m.add_theme_constant_override("margin_bottom", 32)
	root.add_child(m)
	return m


## Keeps UI away from camera notches on phones (landscape: left/right edges).
static func _safe_margins(root: Control) -> Vector2:
	var screen := DisplayServer.screen_get_size()
	var safe := DisplayServer.get_display_safe_area()
	if screen.x <= 0 or safe.size.x <= 0:
		return Vector2.ZERO
	var scale := root.get_viewport_rect().size.x / float(screen.x)
	return Vector2(safe.position.x * scale, (screen.x - safe.end.x) * scale)


static func toast(root: Control, text: String, color: Color = BAD) -> void:
	var l := label(text, 28, TEXT)
	var p := card_panel(Color(color, 0.92), 18)
	p.add_child(l)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(p)
	p.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_KEEP_SIZE, 40)
	p.position.y = 30
	p.modulate.a = 0.0
	var tw := p.create_tween()
	tw.tween_property(p, "modulate:a", 1.0, 0.2)
	tw.tween_interval(2.2)
	tw.tween_property(p, "modulate:a", 0.0, 0.4)
	tw.tween_callback(p.queue_free)


# --- Chat emoji -------------------------------------------------------------

static var _emoji_cache := {}


static func emoji_texture(id: int) -> Texture2D:
	if not _emoji_cache.has(id):
		var path := "res://assets/ui/emoji/e%d.png" % id
		_emoji_cache[id] = load(path) if ResourceLoader.exists(path) else null
	return _emoji_cache[id]


## A round button showing one of the game's colour emoji; grows when pressed.
static func emoji_button(id: int, px: float = 92.0) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(px, px)
	b.icon = emoji_texture(id)
	b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_stylebox_override("normal", style(Color(1, 1, 1, 0.06), int(px / 2.0), 0))
	b.add_theme_stylebox_override("hover", style(Color(1, 1, 1, 0.16), int(px / 2.0), 0))
	b.add_theme_stylebox_override("pressed", style(Color(1, 1, 1, 0.24), int(px / 2.0), 0))
	for k in ["normal", "hover", "pressed"]:
		(b.get_theme_stylebox(k) as StyleBoxFlat).set_content_margin_all(px * 0.1)
	b.pivot_offset = Vector2(px, px) / 2.0
	b.button_down.connect(func() -> void:
		b.create_tween().tween_property(b, "scale", Vector2(1.18, 1.18), 0.08))
	b.button_up.connect(func() -> void:
		b.create_tween().tween_property(b, "scale", Vector2.ONE, 0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT))
	return b


## A big colour emoji bursts out of the player's avatar with its own
## reaction (tears, hearts, sparks, confetti ...).
static func pop_emoji(parent: Control, id: int, anchor: Rect2) -> void:
	EmojiFx.pop(parent, id, anchor.get_center())
