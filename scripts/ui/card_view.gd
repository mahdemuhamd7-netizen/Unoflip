class_name CardView
extends Control
## A printed card, vector-drawn so it is sharp on every screen, rendered with
## a fake-3D shader (perspective tilt, lighting, gloss, paper grain).
## Light faces: colored card, white oval. Dark faces: dark oval, neon symbols.
## Call flip_to() to turn the card over in 3D to another face.

signal pressed(card_id: int)

const K := CardDefs.Kind
const SHADER := preload("res://shaders/card3d.gdshader")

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
## Which side this face belongs to (wild cards share the "WILD" color on both
## sides). -1 = guess from the color.
var side: int = -1:
	set(v):
		side = v
		queue_redraw()
## 3D pose in degrees.
var tilt_x: float = 0.0:
	set(v):
		tilt_x = v
		_mat.set_shader_parameter("rot_x", deg_to_rad(v))
## Camera distance for the 3D tilt, in card heights: smaller = stronger
## perspective (cards lying on the table use a short one).
var depth: float = 0.0:
	set(v):
		depth = v
		_mat.set_shader_parameter("perspective", maxf(200.0, custom_minimum_size.y * v) if v > 0.0 else 1100.0)
var tilt_y: float = 0.0:
	set(v):
		tilt_y = v
		_mat.set_shader_parameter("rot_y", deg_to_rad(v))
var shadow_strength: float = 1.0:
	set(v):
		shadow_strength = v
		queue_redraw()

var _mat := ShaderMaterial.new()

static var _card_font: FontVariation


## Heavy, slightly slanted cut of Cairo for card numbers and indices.
static func card_font() -> Font:
	if _card_font == null:
		var ts := TextServerManager.get_primary_interface()
		_card_font = FontVariation.new()
		_card_font.base_font = load("res://assets/fonts/Cairo.ttf")
		_card_font.variation_opentype = {ts.name_to_tag("wght"): 1000, ts.name_to_tag("slnt"): 11}
	return _card_font


var _last_tap_ms := -1000


func _init(w: float = 132.0) -> void:
	custom_minimum_size = Vector2(w, w * 1.5)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_STOP
	_mat.shader = SHADER
	material = _mat
	_mat.set_shader_parameter("card_size", custom_minimum_size)
	resized.connect(func() -> void: _mat.set_shader_parameter("card_size", size))


func _gui_input(event: InputEvent) -> void:
	if not interactive:
		return
	var tapped: bool = (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) \
		or (event is InputEventScreenTouch and event.pressed)
	if tapped:
		accept_event()
		# One finger press arrives as both a touch and an emulated mouse
		# click; count it once.
		var now := Time.get_ticks_msec()
		if now - _last_tap_ms < 150:
			return
		_last_tap_ms = now
		pressed.emit(card_id)


## Turns the card over in 3D: edge-on halfway, then the new face appears.
func flip_to(new_face: Dictionary, new_side: int, duration: float = 0.45, delay: float = 0.0) -> Tween:
	var tw := create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
	tw.tween_property(self, "tilt_y", 90.0, duration * 0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.tween_callback(_swap_face.bind(new_face, new_side))
	tw.tween_property(self, "tilt_y", 0.0, duration * 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return tw


func _swap_face(new_face: Dictionary, new_side: int) -> void:
	face = new_face
	side = new_side
	tilt_y = -90.0


static func is_dark_color(color: int) -> bool:
	return CardDefs.DARK_COLORS.has(color)


# ===========================================================================
# Drawing
# ===========================================================================

func _draw() -> void:
	if face.is_empty():
		_round_rect_outline(Rect2(Vector2.ZERO, size), size.x * 0.1, Color(1, 1, 1, 0.25), 3.0)
		return
	var color := int(face["c"])
	var kind := int(face["k"])
	var number := int(face["n"])
	var w := size.x
	var h := size.y
	var dark := is_dark_color(color) or kind == K.WILD_DRAW_COLOR or kind == K.DRAW_FIVE \
		or kind == K.SKIP_EVERYONE or (color == CardDefs.CardColor.WILD and side == CardDefs.Side.DARK)
	var base: Color = CardDefs.COLOR_VALUES[color]
	var lift := -h * 0.07 if playable else 0.0
	var rect := Rect2(Vector2(0, lift), size)
	var radius := w * 0.1

	# Soft shadow on the table, longer when the card is lifted.
	if shadow_strength > 0.0:
		var sh_off := Vector2(w * 0.03, h * (0.025 + (0.06 if playable else 0.0)))
		for i in 4:
			var g := float(i)
			_round_rect(Rect2(rect.position + sh_off - Vector2(g, g) * 1.5, rect.size + Vector2(g, g) * 3.0),
				radius + g * 2.0, Color(0, 0, 0, 0.085 * shadow_strength))

	# Card stock: white (light side) or near-black (dark side) border.
	var stock_top := Color("#ffffff") if not dark else Color("#2b2635")
	var stock_bottom := Color("#e2dfe9") if not dark else Color("#100e16")
	_gradient_round_rect(rect, radius, stock_top, stock_bottom)
	_round_rect_outline(rect, radius, Color(0, 0, 0, 0.2), 1.5)

	# Colored body with a printed gradient.
	var body := rect.grow(-w * 0.06)
	var body_base := base if color != CardDefs.CardColor.WILD else Color("#17141f")
	_gradient_round_rect(body, radius * 0.7, body_base.lightened(0.2), body_base.darkened(0.22))
	# Embossed edge: light on the top-left, darker on the bottom-right.
	_round_rect_outline(body.grow(-1.5), radius * 0.65, Color(1, 1, 1, 0.35), 2.0)

	# Center oval, tilted, with an inner shadow.
	var center := body.get_center()
	var radii := Vector2(body.size.x * 0.47, body.size.y * 0.37)
	if color == CardDefs.CardColor.WILD:
		_draw_wild_quadrants(center, radii, dark)
	else:
		draw_colored_polygon(_ellipse(center + Vector2(0, h * 0.012), radii, -0.45), Color(0, 0, 0, 0.25))
		var oval := _ellipse(center, radii, -0.45)
		var oc := PackedColorArray()
		for pt in oval:
			var t := clampf((pt.y - (center.y - radii.y)) / (radii.y * 2.0), 0.0, 1.0)
			oc.append(Color("#ffffff").lerp(Color("#e6e3ee"), t) if not dark else Color("#1d1928").lerp(Color("#0b0910"), t))
		draw_polygon(oval, oc)
		draw_polyline(_closed(_ellipse(center, radii, -0.45)), Color(body_base.darkened(0.35), 0.45), maxf(1.0, w * 0.012), true)

	var ink := base if color != CardDefs.CardColor.WILD else Color.WHITE
	if dark and color != CardDefs.CardColor.WILD:
		ink = base.lightened(0.18)
	var font := card_font()
	_draw_symbol(kind, number, center, body, ink, font, int(h * 0.31), dark)

	# Corner indices, top-left and upside-down bottom-right like a real card.
	var cs := h * 0.13
	_draw_corner(kind, number, body.position + Vector2(w * 0.05, 0), cs, font)
	draw_set_transform(body.end, PI, Vector2.ONE)
	_draw_corner(kind, number, Vector2(w * 0.05, 0), cs, font)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	if playable:
		_round_rect_outline(rect.grow(3), radius + 3, UiKit.ACCENT, 4.0)
	if dimmed:
		_round_rect(rect, radius, Color(0, 0, 0, 0.42))


func _corner_text(kind: int, number: int) -> String:
	match kind:
		K.NUMBER: return str(number)
		K.DRAW_ONE: return "+1"
		K.WILD_DRAW_TWO: return "+2"
		K.DRAW_FIVE: return "+5"
		K.WILD_DRAW_COLOR: return "+?"
		K.FLIP: return "F"
		K.WILD: return "W"
	return ""


func _draw_corner(kind: int, number: int, top_left: Vector2, cs: float, font: Font) -> void:
	var c := top_left + Vector2(cs * 0.45, cs * 0.75)
	var r := cs * 0.36
	match kind:
		K.SKIP:
			_skip_icon(c + Vector2(1, 1), r, Color(0, 0, 0, 0.5))
			_skip_icon(c, r, Color.WHITE)
		K.SKIP_EVERYONE:
			for o in [Vector2(-r * 0.3, -r * 0.3), Vector2(r * 0.5, r * 0.4)]:
				_skip_icon(c + o, r * 0.7, Color.WHITE)
		K.REVERSE:
			_reverse_icon(c, r, Color.WHITE)
		_:
			_text(font, top_left + Vector2(0, cs * 1.05), _corner_text(kind, number), int(cs), Color.WHITE)


func _draw_symbol(kind: int, number: int, c: Vector2, body: Rect2, ink: Color, font: Font, fs: int, dark: bool) -> void:
	var r := body.size.x * 0.3
	match kind:
		K.NUMBER:
			var t := str(number)
			_text_centered(t, c, ink, font, int(fs * 1.12), dark)
			if number == 6 or number == 9:
				# Underline so 6 and 9 can't be confused upside-down.
				var tw := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				var y := fs * 0.52
				draw_line(c + Vector2(-tw * 0.42, y), c + Vector2(tw * 0.38, y), Color(0, 0, 0, 0.8), fs * 0.1, true)
				draw_line(c + Vector2(-tw * 0.42, y), c + Vector2(tw * 0.38, y), ink, fs * 0.065, true)
		K.DRAW_ONE, K.DRAW_FIVE:
			_icon(func(o: Vector2, col: Color) -> void: _mini_cards(c + o + Vector2(0, -r * 0.18), r, col, 1 if kind == K.DRAW_ONE else 3), r, ink, dark)
			_text_centered(_corner_text(kind, number), c + Vector2(0, r * 0.78), ink, font, int(fs * 0.5), dark)
		K.WILD_DRAW_TWO, K.WILD_DRAW_COLOR:
			_text_centered(_corner_text(kind, number), c, Color.WHITE, font, int(fs * 0.9), dark)
		K.SKIP:
			_icon(func(o: Vector2, col: Color) -> void: _skip_icon(c + o, r, col), r, ink, dark)
		K.SKIP_EVERYONE:
			_icon(func(o: Vector2, col: Color) -> void:
				_skip_icon(c + o + Vector2(-r * 0.33, -r * 0.3), r * 0.72, col)
				_skip_icon(c + o + Vector2(r * 0.33, r * 0.3), r * 0.72, col), r, ink, dark)
		K.REVERSE:
			_icon(func(o: Vector2, col: Color) -> void: _reverse_icon(c + o, r, col), r, ink, dark)
		K.FLIP:
			_icon(func(o: Vector2, col: Color) -> void: _flip_icon(c + o, r, col), r, ink, dark)


## Draws an icon like printed ink: drop shadow, a black keyline all around,
## the colored fill, and on the dark side a soft neon glow.
func _icon(fn: Callable, r: float, ink: Color, dark: bool) -> void:
	if dark:
		for k in 3:
			var g := r * (0.16 - k * 0.04)
			for i in 10:
				fn.call(Vector2.from_angle(TAU * i / 10.0) * g, Color(ink, 0.07))
	fn.call(Vector2(r * 0.07, r * 0.09), Color(0, 0, 0, 0.45))
	var w := r * 0.055
	for i in 8:
		fn.call(Vector2.from_angle(TAU * i / 8.0) * w, Color(0, 0, 0, 0.85))
	fn.call(Vector2.ZERO, ink)


func _text(font: Font, pos: Vector2, t: String, fs: int, col: Color) -> void:
	draw_string_outline(font, pos, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, maxi(2, int(fs * 0.16)), Color(0, 0, 0, 0.6),
		TextServer.JUSTIFICATION_NONE, TextServer.DIRECTION_LTR)
	draw_string(font, pos, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col, TextServer.JUSTIFICATION_NONE, TextServer.DIRECTION_LTR)


## Big center text: neon glow (dark side), offset shadow, black keyline.
func _text_centered(t: String, c: Vector2, col: Color, font: Font, fs: int, dark: bool = false) -> void:
	var sz := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, TextServer.JUSTIFICATION_NONE, TextServer.DIRECTION_LTR)
	var pos := c + Vector2(-sz.x / 2.0, fs * 0.36)
	if dark:
		for k in 3:
			draw_string_outline(font, pos, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, int(fs * (0.34 - k * 0.09)), Color(col, 0.1),
				TextServer.JUSTIFICATION_NONE, TextServer.DIRECTION_LTR)
	draw_string_outline(font, pos + Vector2(fs * 0.045, fs * 0.055), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, maxi(2, int(fs * 0.12)),
		Color(0, 0, 0, 0.4), TextServer.JUSTIFICATION_NONE, TextServer.DIRECTION_LTR)
	draw_string_outline(font, pos, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, maxi(2, int(fs * 0.12)), Color(0, 0, 0, 0.9),
		TextServer.JUSTIFICATION_NONE, TextServer.DIRECTION_LTR)
	draw_string(font, pos, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col, TextServer.JUSTIFICATION_NONE, TextServer.DIRECTION_LTR)
	# Thin highlight on the upper half of the glyphs.
	draw_string(font, pos + Vector2(-fs * 0.012, -fs * 0.015), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.18),
		TextServer.JUSTIFICATION_NONE, TextServer.DIRECTION_LTR)


func _mini_cards(c: Vector2, r: float, col: Color, count: int) -> void:
	var cw := r * 0.62
	var ch := cw * 1.45
	for i in count:
		var off := Vector2((i - (count - 1) / 2.0) * cw * 0.42, -(count - 1 - i) * cw * 0.14)
		var rr := Rect2(c + off - Vector2(cw, ch) / 2.0, Vector2(cw, ch))
		_round_rect(rr, cw * 0.16, col)
		if col.a > 0.9 and col != Color(0, 0, 0, 0.85):
			_round_rect_outline(rr.grow(-cw * 0.08), cw * 0.1, Color(1, 1, 1, 0.75), maxf(1.5, cw * 0.05))


func _skip_icon(c: Vector2, r: float, col: Color) -> void:
	draw_arc(c, r, 0, TAU, 48, col, r * 0.24, true)
	var d := Vector2(r, -r).normalized() * r * 0.88
	draw_line(c - d, c + d, col, r * 0.24, true)


func _reverse_icon(c: Vector2, r: float, col: Color) -> void:
	for s in [-1, 1]:
		var a0 := -PI * 0.1 if s == 1 else PI * 0.9
		draw_arc(c, r * 0.75, a0, a0 + PI * 0.75, 28, col, r * 0.22, true)
		var tip_a := a0 + PI * 0.75
		var tip := c + Vector2(cos(tip_a), sin(tip_a)) * r * 0.75
		var dir := Vector2(-sin(tip_a), cos(tip_a))
		var nrm := Vector2(cos(tip_a), sin(tip_a))
		draw_colored_polygon(PackedVector2Array([tip + dir * r * 0.36, tip + nrm * r * 0.28, tip - nrm * r * 0.28]), col)


func _flip_icon(c: Vector2, r: float, col: Color) -> void:
	# Two cards, one turning over, with a curved arrow above.
	var w := r * 0.72
	var h := r * 1.05
	_round_rect(Rect2(c + Vector2(-w - r * 0.12, -h * 0.35), Vector2(w, h)), w * 0.15, col)
	_round_rect_outline(Rect2(c + Vector2(r * 0.12, -h * 0.35), Vector2(w, h)), w * 0.15, col, r * 0.13)
	var ac := c + Vector2(0, -h * 0.42)
	draw_arc(ac, r * 0.5, PI * 1.12, PI * 1.85, 18, col, r * 0.14, true)
	var tip := ac + Vector2(cos(PI * 1.85), sin(PI * 1.85)) * r * 0.5
	draw_colored_polygon(PackedVector2Array([tip + Vector2(r * 0.24, r * 0.06), tip + Vector2(-r * 0.12, -r * 0.2), tip + Vector2(-r * 0.04, r * 0.22)]), col)


func _draw_wild_quadrants(c: Vector2, radii: Vector2, dark: bool) -> void:
	var colors := CardDefs.DARK_COLORS if dark else CardDefs.LIGHT_COLORS
	draw_colored_polygon(_ellipse(c + Vector2(0, size.y * 0.012), radii, -0.45), Color(0, 0, 0, 0.35))
	for q in 4:
		var pts := PackedVector2Array([c])
		for i in 13:
			var a := q * PI / 2 + i * (PI / 2) / 12
			pts.append(c + Vector2(cos(a) * radii.x, sin(a) * radii.y).rotated(-0.45))
		var qc: Color = CardDefs.COLOR_VALUES[colors[q]]
		draw_colored_polygon(pts, qc)
	draw_polyline(_closed(_ellipse(c, radii, -0.45)), Color(1, 1, 1, 0.85), maxf(1.5, size.x * 0.018), true)


# --- primitives ---------------------------------------------------------------

func _rounded_points(r: Rect2, radius: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	radius = minf(radius, minf(r.size.x, r.size.y) / 2.0)
	var corners := [
		[r.position + Vector2(radius, radius), PI],
		[Vector2(r.end.x - radius, r.position.y + radius), PI * 1.5],
		[r.end - Vector2(radius, radius), 0.0],
		[Vector2(r.position.x + radius, r.end.y - radius), PI * 0.5],
	]
	for cr in corners:
		for i in 7:
			var a: float = cr[1] + (PI / 2.0) * i / 6.0
			pts.append(cr[0] + Vector2(cos(a), sin(a)) * radius)
	return pts


func _round_rect(r: Rect2, radius: float, col: Color) -> void:
	draw_colored_polygon(_rounded_points(r, radius), col)


func _gradient_round_rect(r: Rect2, radius: float, top: Color, bottom: Color) -> void:
	var pts := _rounded_points(r, radius)
	var cols := PackedColorArray()
	for p in pts:
		var t := clampf((p.y - r.position.y) / r.size.y * 0.8 + (p.x - r.position.x) / r.size.x * 0.2, 0.0, 1.0)
		cols.append(top.lerp(bottom, t))
	draw_polygon(pts, cols)


func _round_rect_outline(r: Rect2, radius: float, col: Color, width: float) -> void:
	draw_polyline(_closed(_rounded_points(r, radius)), col, width, true)


func _closed(pts: PackedVector2Array) -> PackedVector2Array:
	var out := pts.duplicate()
	out.append(pts[0])
	return out


func _ellipse(c: Vector2, radii: Vector2, angle: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 56:
		var a := TAU * i / 56
		pts.append(c + Vector2(cos(a) * radii.x, sin(a) * radii.y).rotated(angle))
	return pts
