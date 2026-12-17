class_name AvatarView
extends Control
## Round player avatar: color by avatar index, first letter of the name,
## a status ring (online / offline / bot) and an optional host star.

signal pressed

var avatar: int = 0:
	set(v):
		avatar = v
		queue_redraw()
var player_name: String = "":
	set(v):
		player_name = v
		queue_redraw()
var connected: bool = true:
	set(v):
		connected = v
		queue_redraw()
var bot: bool = false:
	set(v):
		bot = v
		queue_redraw()
var host: bool = false:
	set(v):
		host = v
		queue_redraw()
var highlight: bool = false:
	set(v):
		highlight = v
		queue_redraw()
var muted: bool = false:
	set(v):
		muted = v
		queue_redraw()


func _init(diameter: float = 96.0) -> void:
	custom_minimum_size = Vector2(diameter, diameter)


func _gui_input(event: InputEvent) -> void:
	if (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) \
			or (event is InputEventScreenTouch and event.pressed):
		pressed.emit()
		accept_event()


func _draw() -> void:
	var c := size / 2.0
	var r := minf(size.x, size.y) / 2.0
	if highlight:
		draw_circle(c, r, Color(UiKit.ACCENT, 0.9))
	var ring := UiKit.GOOD if connected else (UiKit.MUTED if bot else UiKit.BAD)
	draw_circle(c, r - (4 if highlight else 0), ring)
	var base: Color = UiKit.AVATAR_COLORS[posmod(avatar, UiKit.AVATAR_COLORS.size())]
	draw_circle(c, r - 8, base.darkened(0.15))
	draw_circle(c + Vector2(-r * 0.15, -r * 0.2), r * 0.45, Color(1, 1, 1, 0.08))
	var font := get_theme_default_font()
	var letter := "🤖" if bot else (player_name.substr(0, 1).to_upper() if player_name != "" else "?")
	var fs := int(r * 0.95)
	var tw := font.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	draw_string(font, c + Vector2(-tw.x / 2.0, fs * 0.35), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
	if host:
		_draw_star(c + Vector2(r * 0.7, -r * 0.7), r * 0.28, UiKit.ACCENT)
	if muted:
		draw_circle(c + Vector2(-r * 0.7, r * 0.7), r * 0.26, UiKit.BAD)
		draw_line(c + Vector2(-r * 0.85, r * 0.55), c + Vector2(-r * 0.55, r * 0.85), Color.WHITE, 4)


func _draw_star(p: Vector2, rad: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 10:
		var a := -PI / 2 + i * PI / 5
		var rr := rad if i % 2 == 0 else rad * 0.45
		pts.append(p + Vector2(cos(a), sin(a)) * rr)
	draw_colored_polygon(pts, col)
