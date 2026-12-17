class_name BackgroundView
extends Control
## Animated gradient background with slow drifting light blobs.
## `side_blend` (0 light .. 1 dark) shifts the palette; the game table tweens
## it when the deck flips.

var side_blend: float = 0.0:
	set(v):
		side_blend = v
		queue_redraw()

const LIGHT_BLOBS := [Color("#ff5b3a"), Color("#ffc928"), Color("#2f7cf6")]
const DARK_BLOBS := [Color("#ff4fa3"), Color("#19c6c0"), Color("#8a4dff")]

var _t := 0.0


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	var r := get_rect()
	var top := UiKit.BG_TOP.lerp(Color("#12062a"), side_blend)
	var bottom := UiKit.BG_BOTTOM
	var bands := 24
	for i in bands:
		var y0 := r.size.y * i / bands
		draw_rect(Rect2(0, y0, r.size.x, r.size.y / bands + 1), top.lerp(bottom, float(i) / bands))
	for i in 3:
		var c: Color = LIGHT_BLOBS[i].lerp(DARK_BLOBS[i], side_blend)
		var p := Vector2(
			r.size.x * (0.2 + 0.3 * i) + sin(_t * 0.15 + i * 2.0) * r.size.x * 0.08,
			r.size.y * (0.3 + 0.2 * (i % 2)) + cos(_t * 0.12 + i) * r.size.y * 0.08)
		var radius := r.size.y * 0.45
		for k in 10:
			var f := 1.0 - k / 10.0
			draw_circle(p, radius * f, Color(c, 0.012 + 0.004 * k))
