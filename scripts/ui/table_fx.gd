class_name TableFx
extends Control
## Overlay for table animations: cards flying between hands and piles with a
## 3D arc (lift, spin, flip in mid-air), the big FLIP effect, and confetti.

const CONFETTI_COLORS: Array[Color] = [
	Color("#e8384f"), Color("#ffc928"), Color("#2fbf71"), Color("#2f7cf6"),
	Color("#ff4fa3"), Color("#19c6c0"), Color("#ff8a1f"), Color("#8a4dff"),
]


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	# Positions here are absolute table coordinates: never mirror them for RTL.
	layout_direction = Control.LAYOUT_DIRECTION_LTR


## Flies a card from one global rect to another. If `reveal_face` is given,
## the card starts showing `start_face` and turns over mid-flight.
func fly(start_face: Dictionary, start_side: int, from: Rect2, to: Rect2, duration: float = 0.5,
		reveal_face: Dictionary = {}, reveal_side: int = -1, end_rotation: float = 0.0, delay: float = 0.0) -> Tween:
	var cv := CardView.new(from.size.x)
	cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cv.layout_direction = Control.LAYOUT_DIRECTION_LTR
	cv.face = start_face
	cv.side = start_side
	cv.pivot_offset = cv.size / 2.0
	cv.visible = delay <= 0.0
	# Add first, then position: an orphan control would mirror x for RTL.
	add_child(cv)
	cv.position = from.position - global_position
	var scale_to := to.size.x / from.size.x
	var target := to.position - global_position + (to.size - from.size) / 2.0
	var peak := (cv.position + target) / 2.0 + Vector2(0, -minf(220.0, cv.position.distance_to(target) * 0.35))
	var tw := create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
		tw.tween_callback(func() -> void: cv.visible = true)
	tw.set_parallel(true)
	# Arc: up to the peak, then down onto the target, growing as it "lifts".
	tw.tween_method(_bezier.bind(cv, cv.position, peak, target), 0.0, 1.0, duration) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(cv, "rotation", end_rotation + randf_range(-0.15, 0.15), duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(cv, "scale", Vector2.ONE * scale_to, duration)
	tw.tween_property(cv, "tilt_x", -28.0, duration * 0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.chain().tween_property(cv, "tilt_x", 0.0, 0.12)
	if not reveal_face.is_empty():
		cv.flip_to(reveal_face, reveal_side, duration * 0.8, delay + duration * 0.1)
	tw.chain().tween_callback(cv.queue_free)
	return tw


func _bezier(t: float, cv: CardView, a: Vector2, b: Vector2, c: Vector2) -> void:
	if is_instance_valid(cv):
		cv.position = (1.0 - t) * (1.0 - t) * a + 2.0 * (1.0 - t) * t * b + t * t * c


## Big FLIP moment: flash, a shock ring from the discard pile, sparks.
func flip_burst(center_global: Vector2, to_dark: bool) -> void:
	var flash := ColorRect.new()
	flash.color = Color(1, 1, 1, 0.0) if not to_dark else Color(0.6, 0.3, 1.0, 0.0)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(flash)
	var tw := flash.create_tween()
	tw.tween_property(flash, "color:a", 0.45, 0.08)
	tw.tween_property(flash, "color:a", 0.0, 0.5)
	tw.tween_callback(flash.queue_free)
	var ring := _Ring.new()
	ring.position = center_global - global_position
	ring.color = Color("#19c6c0") if to_dark else Color("#ffc928")
	add_child(ring)
	_sparks(center_global, CONFETTI_COLORS.slice(4) if to_dark else CONFETTI_COLORS.slice(0, 4), 70, 0.9)
	var title := UiKit.label("FLIP!", 140, Color.WHITE)
	title.add_theme_constant_override("outline_size", 24)
	title.add_theme_color_override("font_outline_color", Color("#8a4dff") if to_dark else Color("#ff5b3a"))
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(title)
	title.size = Vector2(800, 200)
	title.pivot_offset = title.size / 2.0
	title.position = center_global - global_position - title.size / 2.0 + Vector2(0, -260)
	title.scale = Vector2(0.2, 0.2)
	var tt := title.create_tween()
	tt.tween_property(title, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tt.tween_interval(0.5)
	tt.tween_property(title, "modulate:a", 0.0, 0.35)
	tt.tween_callback(title.queue_free)


func _effects_on() -> bool:
	return bool(GameSettings.get_value("graphics", "particles"))


func confetti() -> void:
	if not _effects_on():
		return
	var p := CPUParticles2D.new()
	p.position = Vector2(size.x / 2.0, -20)
	p.amount = 220
	p.lifetime = 3.5
	p.one_shot = true
	p.explosiveness = 0.85
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = Vector2(size.x / 2.0, 10)
	p.direction = Vector2(0, 1)
	p.spread = 30
	p.gravity = Vector2(0, 520)
	p.initial_velocity_min = 120
	p.initial_velocity_max = 420
	p.angular_velocity_min = -540
	p.angular_velocity_max = 540
	p.scale_amount_min = 8
	p.scale_amount_max = 16
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.25, 0.5, 0.75, 1.0])
	grad.colors = PackedColorArray([CONFETTI_COLORS[0], CONFETTI_COLORS[1], CONFETTI_COLORS[2], CONFETTI_COLORS[3], CONFETTI_COLORS[4]])
	p.color_initial_ramp = grad
	add_child(p)
	p.emitting = true
	get_tree().create_timer(4.0).timeout.connect(p.queue_free)


func _sparks(center_global: Vector2, colors: Array[Color], amount: int, life: float) -> void:
	if not _effects_on():
		return
	var p := CPUParticles2D.new()
	p.position = center_global - global_position
	p.amount = amount
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = 1.0
	p.spread = 180
	p.gravity = Vector2(0, 300)
	p.initial_velocity_min = 250
	p.initial_velocity_max = 650
	p.scale_amount_min = 5
	p.scale_amount_max = 11
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 1.0])
	grad.colors = PackedColorArray([colors[0], colors[colors.size() - 1]])
	p.color_initial_ramp = grad
	var fade := Gradient.new()
	fade.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0)])
	p.color_ramp = fade
	add_child(p)
	p.emitting = true
	get_tree().create_timer(life + 0.5).timeout.connect(p.queue_free)


class _Ring:
	extends Node2D
	var color := Color.WHITE
	var _r := 20.0
	var _a := 1.0

	func _ready() -> void:
		var tw := create_tween().set_parallel(true)
		tw.tween_property(self, "_r", 900.0, 0.7).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(self, "_a", 0.0, 0.7)
		tw.chain().tween_callback(queue_free)

	func _process(_d: float) -> void:
		queue_redraw()

	func _draw() -> void:
		draw_arc(Vector2.ZERO, _r, 0, TAU, 96, Color(color, _a), 18.0 * _a + 2.0, true)
