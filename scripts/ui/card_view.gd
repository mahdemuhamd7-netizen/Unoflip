class_name CardView
extends Control
## Draws one card face from a CardFace dictionary ({"c","k","n"}).
## Vector-drawn so it is sharp on every screen density. Light faces use a
## white center oval; dark faces a dark oval with neon colored symbols.
## Phase 4 adds the flip shader and textured art on top of this.

signal pressed(card_id: int)

const K := CardDefs.Kind

var card_id: int = -1
var face: Dictionary = {}:
	set(v):
		face = v
		queue_redraw()
var playable: bool = false:
	set(v):
		playable = v
		queue_redraw()
var dimmed: bool = false:
	set(v):
		dimmed = v
		queue_redraw()
var interactive: bool = false
## Which side this face belongs to (needed for wild cards, which share the
## "WILD" color on both sides). -1 = guess from the color.
var side: int = -1:
	set(v):
		side = v
		queue_redraw()


func _init(w: float = 132.0) -> void:
	custom_minimum_size = Vector2(w, w * 1.5)
	mouse_filter = Control.MOUSE_FILTER_STOP


func _gui_input(event: InputEvent) -> void:
	if not interactive:
		return
	var tapped: bool = (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) \
		or (event is InputEventScreenTouch and event.pressed)
	if tapped:
		pressed.emit(card_id)
		accept_event()


static func is_dark_color(color: int) -> bool:
	return CardDefs.DARK_COLORS.has(color)


func _draw() -> void:
	if face.is_empty():
		_draw_empty()
		return
	var color := int(face["c"])
	var kind := int(face["k"])
	var number := int(face["n"])
	var w := size.x
	var h := size.y
	var rect := Rect2(Vector2.ZERO, size)
	var dark := is_dark_color(color) or kind == K.WILD_DRAW_COLOR or kind == K.DRAW_FIVE \
		or kind == K.SKIP_EVERYONE or (color == CardDefs.CardColor.WILD and side == CardDefs.Side.DARK)
	var base: Color = CardDefs.COLOR_VALUES[color]
	var lift := -h * 0.06 if playable else 0.0
	rect.position.y += lift

	# Shadow + body + white border
	var sh := UiKit.style(Color(0, 0, 0, 0.35), int(w * 0.11))
	draw_style_box(sh, Rect2(rect.position + Vector2(0, h * 0.03), rect.size))
	var border := UiKit.style(Color.WHITE if not dark else Color("#1a1626"), int(w * 0.11))
	draw_style_box(border, rect)
	var body_rect := rect.grow(-w * 0.055)
	var body := UiKit.style(base if color != CardDefs.CardColor.WILD else Color("#16131f"), int(w * 0.08))
	draw_style_box(body, body_rect)

	# Center oval (tilted)
	var center := body_rect.get_center()
	var oval := _ellipse(center, Vector2(body_rect.size.x * 0.46, body_rect.size.y * 0.36), -0.45)
	if color == CardDefs.CardColor.WILD:
		_draw_wild_quadrants(center, body_rect, dark)
	else:
		draw_colored_polygon(oval, Color.WHITE if not dark else Color("#141220"))

	var ink := base if color != CardDefs.CardColor.WILD else Color.WHITE
	if dark and color != CardDefs.CardColor.WILD:
		ink = base.lightened(0.15)
	var font := get_theme_default_font()
	var big := int(h * 0.30)
	var small := int(h * 0.12)
	var corner := _corner_text(kind, number)
	_draw_symbol(kind, number, center, body_rect, ink, font, big)
	# Corner indices
	_str(font, body_rect.position + Vector2(w * 0.05, small * 1.05), corner, small, Color.WHITE)
	var cw := font.get_string_size(corner, HORIZONTAL_ALIGNMENT_LEFT, -1, small).x
	_str(font, body_rect.end - Vector2(cw + w * 0.05, small * 0.25), corner, small, Color.WHITE)

	if playable:
		var glow := UiKit.style(Color.TRANSPARENT, int(w * 0.11), 4, UiKit.ACCENT)
		draw_style_box(glow, rect.grow(3))
	if dimmed:
		draw_style_box(UiKit.style(Color(0, 0, 0, 0.45), int(w * 0.11)), rect)


func _draw_empty() -> void:
	draw_style_box(UiKit.style(Color(1, 1, 1, 0.06), int(size.x * 0.11), 3, Color(1, 1, 1, 0.2)), Rect2(Vector2.ZERO, size))


func _corner_text(kind: int, number: int) -> String:
	match kind:
		K.NUMBER: return str(number)
		K.DRAW_ONE: return "+1"
		K.WILD_DRAW_TWO: return "+2"
		K.DRAW_FIVE: return "+5"
		K.WILD_DRAW_COLOR: return "+?"
		K.FLIP: return "F"
		K.REVERSE: return "R"
		K.SKIP: return "S"
		K.SKIP_EVERYONE: return "S*"
		K.WILD: return "W"
	return ""


func _draw_symbol(kind: int, number: int, c: Vector2, body: Rect2, ink: Color, font: Font, fs: int) -> void:
	var r := body.size.x * 0.26
	match kind:
		K.NUMBER:
			_text_centered(str(number), c, ink, font, fs, true)
		K.DRAW_ONE, K.DRAW_FIVE, K.WILD_DRAW_TWO, K.WILD_DRAW_COLOR:
			_text_centered(_corner_text(kind, number), c, ink if kind != K.WILD_DRAW_TWO and kind != K.WILD_DRAW_COLOR else Color.WHITE, font, int(fs * 0.85), true)
		K.SKIP:
			_skip_icon(c, r, ink)
		K.SKIP_EVERYONE:
			_skip_icon(c + Vector2(-r * 0.35, -r * 0.3), r * 0.7, ink)
			_skip_icon(c + Vector2(r * 0.35, r * 0.3), r * 0.7, ink)
		K.REVERSE:
			_reverse_icon(c, r, ink)
		K.FLIP:
			_flip_icon(c, r, ink, font, fs)
		K.WILD:
			pass


func _text_centered(t: String, c: Vector2, col: Color, font: Font, fs: int, outline: bool) -> void:
	var sz := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var pos := c + Vector2(-sz.x / 2.0, fs * 0.36)
	if outline:
		draw_string_outline(font, pos, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, int(fs * 0.12), Color(0, 0, 0, 0.55),
			TextServer.JUSTIFICATION_NONE, TextServer.DIRECTION_LTR)
	_str(font, pos, t, fs, col)


## Card text is always left-to-right ("+2", not "2+"), even in the Arabic UI.
func _str(font: Font, pos: Vector2, t: String, fs: int, col: Color) -> void:
	draw_string(font, pos, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col, TextServer.JUSTIFICATION_NONE, TextServer.DIRECTION_LTR)


func _skip_icon(c: Vector2, r: float, col: Color) -> void:
	draw_arc(c, r, 0, TAU, 40, col, r * 0.22, true)
	var d := Vector2(r, -r).normalized() * r * 0.9
	draw_line(c - d, c + d, col, r * 0.22, true)


func _reverse_icon(c: Vector2, r: float, col: Color) -> void:
	for s in [-1, 1]:
		var a0 := -PI * 0.1 if s == 1 else PI * 0.9
		draw_arc(c, r * 0.75, a0, a0 + PI * 0.75, 24, col, r * 0.2, true)
		var tip_a := a0 + PI * 0.75
		var tip := c + Vector2(cos(tip_a), sin(tip_a)) * r * 0.75
		var dir := Vector2(-sin(tip_a), cos(tip_a))
		var nrm := Vector2(cos(tip_a), sin(tip_a))
		draw_colored_polygon(PackedVector2Array([tip + dir * r * 0.32, tip + nrm * r * 0.25, tip - nrm * r * 0.25]), col)


func _flip_icon(c: Vector2, r: float, col: Color, font: Font, fs: int) -> void:
	var w := r * 0.75
	var h := r * 1.1
	draw_rect(Rect2(c + Vector2(-w - r * 0.15, -h * 0.55), Vector2(w, h)), col, true)
	draw_rect(Rect2(c + Vector2(r * 0.15, -h * 0.45), Vector2(w, h)), col, false, r * 0.12)
	draw_arc(c + Vector2(0, -h * 0.6), r * 0.45, PI * 1.1, PI * 1.9, 16, col, r * 0.12, true)


func _draw_wild_quadrants(c: Vector2, body: Rect2, dark: bool) -> void:
	var colors := CardDefs.DARK_COLORS if dark else CardDefs.LIGHT_COLORS
	var radii := Vector2(body.size.x * 0.46, body.size.y * 0.36)
	for q in 4:
		var pts := PackedVector2Array([c])
		for i in 13:
			var a := q * PI / 2 + i * (PI / 2) / 12
			pts.append(c + _rot(Vector2(cos(a) * radii.x, sin(a) * radii.y), -0.45))
		draw_colored_polygon(pts, CardDefs.COLOR_VALUES[colors[q]])


func _ellipse(c: Vector2, radii: Vector2, angle: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 48:
		var a := TAU * i / 48
		pts.append(c + _rot(Vector2(cos(a) * radii.x, sin(a) * radii.y), angle))
	return pts


func _rot(v: Vector2, a: float) -> Vector2:
	return v.rotated(a)
