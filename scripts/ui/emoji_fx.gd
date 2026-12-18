class_name EmojiFx
extends RefCounted
## Living chat emoji: every emoji has its own little reaction, and an emoji
## can be thrown from one player to another (it flies, hits, and the target
## shakes). Cheap: a few TextureRects/ColorRects and tweens, no shaders.

const GRIN := 0
const LAUGH := 1
const COOL := 2
const WOW := 3
const ANGRY := 4
const CRY := 5
const TONGUE := 6
const HEART_EYES := 7
const THUMBS := 8
const FIRE := 9
const PARTY := 10
const HEART := 11

const SIZE := 150.0


static func _sprite(parent: Control, id: int, px: float) -> TextureRect:
	var t := TextureRect.new()
	t.texture = UiKit.emoji_texture(id)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.layout_direction = Control.LAYOUT_DIRECTION_LTR
	parent.add_child(t)
	t.size = Vector2(px, px)
	t.pivot_offset = t.size / 2.0
	return t


## Emoji pops out at `center`, plays its reaction, then floats away.
static func pop(parent: Control, id: int, center: Vector2) -> void:
	var t := _sprite(parent, id, SIZE)
	t.position = center - t.size / 2.0
	t.scale = Vector2(0.1, 0.1)
	var tw := t.create_tween()
	tw.tween_property(t, "scale", Vector2(1.35, 1.35), 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(t, "scale", Vector2.ONE, 0.12)
	tw.tween_callback(func() -> void: react(parent, id, t))
	tw.tween_interval(1.9)
	tw.tween_property(t, "position:y", t.position.y - 90, 0.55).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(t, "modulate:a", 0.0, 0.55)
	tw.tween_callback(t.queue_free)


## Thrown emoji: flies in an arc from one player to another, splats, and
## the target avatar gets knocked.
static func throw(parent: Control, id: int, from: Vector2, to: Vector2, target: Control = null) -> void:
	var t := _sprite(parent, id, 110.0)
	t.position = from - t.size / 2.0
	var mid := (from + to) / 2.0 + Vector2(0, -minf(260.0, from.distance_to(to) * 0.4))
	var dur := 0.6
	var tw := t.create_tween()
	tw.tween_method(func(k: float) -> void:
		var p := from.lerp(mid, k).lerp(mid.lerp(to, k), k)
		t.position = p - t.size / 2.0
		t.rotation = k * TAU * 1.5, 0.0, 1.0, dur).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func() -> void:
		t.rotation = 0.0
		burst(parent, to, _burst_colors(id), 14, 120.0)
		if target != null and is_instance_valid(target):
			_knock(target)
		react(parent, id, t))
	tw.tween_property(t, "scale", Vector2(1.5, 1.5), 0.12).set_trans(Tween.TRANS_BACK)
	tw.tween_property(t, "scale", Vector2(1.15, 1.15), 0.12)
	tw.tween_interval(1.5)
	tw.tween_property(t, "modulate:a", 0.0, 0.4)
	tw.tween_callback(t.queue_free)


## The emoji's own reaction, started once it has landed.
static func react(parent: Control, id: int, t: TextureRect) -> void:
	if not is_instance_valid(t):
		return
	var c := t.position + t.size / 2.0
	var tw := t.create_tween()
	match id:
		LAUGH:
			for k in 5:
				tw.tween_property(t, "position:y", t.position.y - 22, 0.08)
				tw.parallel().tween_property(t, "rotation", deg_to_rad(10.0 if k % 2 == 0 else -10.0), 0.08)
				tw.tween_property(t, "position:y", t.position.y, 0.08)
			tw.tween_property(t, "rotation", 0.0, 0.06)
			_drops(parent, c, Color("#6cc8ff"), 6, true)
		ANGRY:
			for k in 8:
				tw.tween_property(t, "position:x", t.position.x + (10.0 if k % 2 == 0 else -10.0), 0.04)
			tw.tween_property(t, "position:x", t.position.x, 0.04)
			tw.parallel().tween_property(t, "modulate", Color(1.4, 0.7, 0.7), 0.15)
			tw.tween_property(t, "modulate", Color.WHITE, 0.3)
			_steam(parent, c + Vector2(-50, -60))
			_steam(parent, c + Vector2(50, -60))
		CRY:
			_drops(parent, c + Vector2(-35, 10), Color("#3aa8ff"), 6, false)
			_drops(parent, c + Vector2(35, 10), Color("#3aa8ff"), 6, false)
			tw.tween_property(t, "scale", Vector2(1.0, 0.9), 0.3)
			tw.tween_property(t, "scale", Vector2.ONE, 0.3)
		HEART_EYES, HEART:
			for k in 3:
				tw.tween_property(t, "scale", Vector2(1.25, 1.25), 0.12).set_trans(Tween.TRANS_SINE)
				tw.tween_property(t, "scale", Vector2.ONE, 0.2)
			for k in 6:
				_float_mini(parent, HEART, c + Vector2(randf_range(-60, 60), randf_range(-20, 30)), k * 0.12)
		FIRE:
			for k in 6:
				tw.tween_property(t, "scale", Vector2(0.92, 1.12), 0.1)
				tw.tween_property(t, "scale", Vector2(1.05, 0.95), 0.1)
			tw.tween_property(t, "scale", Vector2.ONE, 0.1)
			for k in 12:
				_spark(parent, c + Vector2(randf_range(-40, 40), 20), [Color("#ffd23d"), Color("#ff8a1f"), Color("#ff3d1f")][k % 3], k * 0.07)
		PARTY:
			tw.tween_property(t, "rotation", deg_to_rad(-25.0), 0.1)
			tw.tween_property(t, "rotation", 0.0, 0.25).set_trans(Tween.TRANS_BACK)
			burst(parent, c + Vector2(30, -30), [Color("#ff4f6d"), Color("#ffd23d"), Color("#3ad1ff"), Color("#35d07f"), Color("#7a3cff")], 26, 220.0)
		THUMBS:
			tw.tween_property(t, "rotation", deg_to_rad(-20.0), 0.12)
			tw.tween_property(t, "position:y", t.position.y - 30, 0.12)
			tw.tween_property(t, "position:y", t.position.y, 0.2).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(t, "rotation", 0.0, 0.2)
			_stars(parent, c)
		COOL:
			tw.tween_property(t, "rotation", deg_to_rad(-12.0), 0.15)
			tw.tween_property(t, "rotation", 0.0, 0.25).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
			_glint(parent, c + Vector2(30, -18))
		WOW:
			tw.tween_property(t, "scale", Vector2(1.5, 1.5), 0.1)
			tw.tween_property(t, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
			_ring(parent, c)
		_: # grin, tongue
			for k in 4:
				tw.tween_property(t, "rotation", deg_to_rad(14.0 if k % 2 == 0 else -14.0), 0.1)
			tw.tween_property(t, "rotation", 0.0, 0.1)


# --- little effects ---------------------------------------------------------

static func _dot(parent: Control, color: Color, px: float) -> Panel:
	var d := Panel.new()
	var st := UiKit.style(color, int(px / 2.0), 0)
	d.add_theme_stylebox_override("panel", st)
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	d.layout_direction = Control.LAYOUT_DIRECTION_LTR
	parent.add_child(d)
	d.size = Vector2(px, px)
	d.pivot_offset = d.size / 2.0
	return d


static func burst(parent: Control, at: Vector2, colors: Array, count: int, radius: float) -> void:
	for i in count:
		var d := _dot(parent, colors[i % colors.size()], randf_range(8, 16))
		if i % 2 == 0:
			d.size = Vector2(d.size.x * 1.8, d.size.y * 0.7)
		d.position = at - d.size / 2.0
		var ang := randf() * TAU
		var dist := randf_range(radius * 0.4, radius)
		var tw := d.create_tween().set_parallel(true)
		tw.tween_property(d, "position", d.position + Vector2(cos(ang), sin(ang)) * dist, 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(d, "rotation", randf_range(-6, 6), 0.7)
		tw.tween_property(d, "position:y", d.position.y + sin(ang) * dist + 70, 0.4).set_delay(0.55)
		tw.tween_property(d, "modulate:a", 0.0, 0.35).set_delay(0.6)
		tw.chain().tween_callback(d.queue_free)


static func _drops(parent: Control, at: Vector2, color: Color, count: int, sideways: bool) -> void:
	for i in count:
		var d := _dot(parent, color, 14)
		d.size = Vector2(12, 18)
		d.position = at
		var dx := randf_range(-70, 70) if sideways else randf_range(-10, 10)
		var tw := d.create_tween().set_parallel(true)
		tw.tween_property(d, "position", at + Vector2(dx, randf_range(80, 140)), 0.7).set_delay(i * 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_property(d, "modulate:a", 0.0, 0.3).set_delay(i * 0.12 + 0.45)
		tw.chain().tween_callback(d.queue_free)


static func _steam(parent: Control, at: Vector2) -> void:
	for i in 4:
		var d := _dot(parent, Color(0.9, 0.9, 0.95, 0.8), 26)
		d.position = at - d.size / 2.0
		d.scale = Vector2(0.4, 0.4)
		var tw := d.create_tween().set_parallel(true)
		tw.tween_property(d, "position:y", d.position.y - 70, 0.7).set_delay(i * 0.15)
		tw.tween_property(d, "scale", Vector2(1.3, 1.3), 0.7).set_delay(i * 0.15)
		tw.tween_property(d, "modulate:a", 0.0, 0.7).set_delay(i * 0.15)
		tw.chain().tween_callback(d.queue_free)


static func _float_mini(parent: Control, id: int, at: Vector2, delay: float) -> void:
	var m := _sprite(parent, id, 40)
	m.position = at - m.size / 2.0
	m.modulate.a = 0.0
	var tw := m.create_tween().set_parallel(true)
	tw.tween_property(m, "modulate:a", 1.0, 0.15).set_delay(delay)
	tw.tween_property(m, "position", m.position + Vector2(randf_range(-30, 30), -130), 1.1).set_delay(delay).set_ease(Tween.EASE_OUT)
	tw.tween_property(m, "modulate:a", 0.0, 0.4).set_delay(delay + 0.8)
	tw.chain().tween_callback(m.queue_free)


static func _spark(parent: Control, at: Vector2, color: Color, delay: float) -> void:
	var d := _dot(parent, color, randf_range(7, 12))
	d.position = at
	d.modulate.a = 0.0
	var tw := d.create_tween().set_parallel(true)
	tw.tween_property(d, "modulate:a", 1.0, 0.05).set_delay(delay)
	tw.tween_property(d, "position", at + Vector2(randf_range(-30, 30), -randf_range(90, 160)), 0.7).set_delay(delay).set_ease(Tween.EASE_OUT)
	tw.tween_property(d, "modulate:a", 0.0, 0.3).set_delay(delay + 0.45)
	tw.chain().tween_callback(d.queue_free)


static func _stars(parent: Control, at: Vector2) -> void:
	for i in 5:
		var ang := -PI / 2.0 + (i - 2) * 0.5
		var l := UiKit.label("✦", 34, Color("#ffd23d"))
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		parent.add_child(l)
		l.position = at + Vector2(cos(ang), sin(ang)) * 70 - Vector2(14, 20)
		l.scale = Vector2(0.2, 0.2)
		var tw := l.create_tween()
		tw.tween_property(l, "scale", Vector2(1.2, 1.2), 0.18).set_delay(i * 0.05)
		tw.tween_property(l, "modulate:a", 0.0, 0.4)
		tw.tween_callback(l.queue_free)


static func _glint(parent: Control, at: Vector2) -> void:
	var l := UiKit.label("✦", 54, Color.WHITE)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	l.position = at - Vector2(20, 30)
	l.pivot_offset = Vector2(20, 30)
	l.scale = Vector2.ZERO
	var tw := l.create_tween()
	tw.tween_property(l, "scale", Vector2(1.3, 1.3), 0.18).set_delay(0.2)
	tw.parallel().tween_property(l, "rotation", PI / 2.0, 0.4).set_delay(0.2)
	tw.tween_property(l, "scale", Vector2.ZERO, 0.2)
	tw.tween_callback(l.queue_free)


static func _ring(parent: Control, at: Vector2) -> void:
	var r := Panel.new()
	var st := UiKit.style(Color(0, 0, 0, 0), 100, 6, Color(1, 1, 1, 0.9))
	r.add_theme_stylebox_override("panel", st)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(r)
	r.size = Vector2(200, 200)
	r.pivot_offset = r.size / 2.0
	r.position = at - r.size / 2.0
	r.scale = Vector2(0.5, 0.5)
	var tw := r.create_tween().set_parallel(true)
	tw.tween_property(r, "scale", Vector2(1.6, 1.6), 0.45).set_ease(Tween.EASE_OUT)
	tw.tween_property(r, "modulate:a", 0.0, 0.45)
	tw.chain().tween_callback(r.queue_free)


static func _knock(target: Control) -> void:
	target.pivot_offset = target.size / 2.0
	var base := target.rotation
	var tw := target.create_tween()
	tw.tween_property(target, "scale", Vector2(0.8, 0.8), 0.06)
	tw.tween_property(target, "rotation", base + 0.35, 0.06)
	tw.tween_property(target, "rotation", base - 0.3, 0.08)
	tw.tween_property(target, "rotation", base + 0.15, 0.08)
	tw.tween_property(target, "rotation", base, 0.08)
	tw.parallel().tween_property(target, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


static func _burst_colors(id: int) -> Array:
	match id:
		ANGRY, FIRE: return [Color("#ff3d1f"), Color("#ff8a1f"), Color("#ffd23d")]
		CRY: return [Color("#3aa8ff"), Color("#bfe9ff")]
		HEART, HEART_EYES: return [Color("#ff4f6d"), Color("#ff9ab0")]
	return [Color("#ffd23d"), Color("#ff9f1c"), Color.WHITE]
