extends Control
## Shows every card face of both sides, big, for design review.
##   xvfb-run godot --rendering-driver opengl3 --path . res://tests/ui/card_gallery.tscn -- --shot=/tmp/g.png

func _ready() -> void:
	theme = UiKit.theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color("#1a1430")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var K := CardDefs.Kind
	var C := CardDefs.CardColor
	var light := [[C.RED, K.NUMBER, 7], [C.YELLOW, K.NUMBER, 6], [C.GREEN, K.DRAW_ONE, -1], [C.BLUE, K.REVERSE, -1],
		[C.RED, K.SKIP, -1], [C.YELLOW, K.FLIP, -1], [C.WILD, K.WILD, -1], [C.WILD, K.WILD_DRAW_TWO, -1]]
	var dark := [[C.PINK, K.NUMBER, 9], [C.TEAL, K.NUMBER, 3], [C.ORANGE, K.DRAW_FIVE, -1], [C.PURPLE, K.REVERSE, -1],
		[C.PINK, K.SKIP_EVERYONE, -1], [C.TEAL, K.FLIP, -1], [C.WILD, K.WILD, -1], [C.WILD, K.WILD_DRAW_COLOR, -1]]
	var rows := [[light, CardDefs.Side.LIGHT], [dark, CardDefs.Side.DARK]]
	for r in rows.size():
		var list: Array = rows[r][0]
		for i in list.size():
			var cv := CardView.new(200)
			add_child(cv)
			cv.side = rows[r][1]
			cv.face = {"c": list[i][0], "k": list[i][1], "n": list[i][2]}
			cv.position = Vector2(30 + i * 236, 40 + r * 330)
	var tilted := CardView.new(200)
	add_child(tilted)
	tilted.side = 0
	tilted.face = {"c": C.BLUE, "k": K.NUMBER, "n": 8}
	tilted.position = Vector2(30, 720)
	tilted.tilt_y = 35
	tilted.tilt_x = -15
	await get_tree().create_timer(0.5).timeout
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			get_viewport().get_texture().get_image().save_png(a.substr(7))
	get_tree().quit()
