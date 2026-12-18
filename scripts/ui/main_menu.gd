extends Control
## Animated main menu: floating 3D cards, a logo that flips between the light
## and dark side every few seconds, menu music, and the settings panel.

const ONLINE_SCENE := "res://scenes/multiplayer/online_menu.tscn"

var _bg: BackgroundView
var _logo: Label
var _logo_dark := false
var _cards: Array[CardView] = []
var _t := 0.0
var _settings: SettingsPanel


func _ready() -> void:
	var m := UiKit.setup_screen(self)
	_bg = get_child(0) as BackgroundView
	AudioManager.play_music("menu", 1.5)

	# Floating cards behind the menu.
	var deck_layer := Control.new()
	deck_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	deck_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	deck_layer.layout_direction = Control.LAYOUT_DIRECTION_LTR
	add_child(deck_layer)
	move_child(deck_layer, 1)
	var K := CardDefs.Kind
	var C := CardDefs.CardColor
	var faces := [
		[{"c": C.RED, "k": K.NUMBER, "n": 7}, 0], [{"c": C.TEAL, "k": K.FLIP, "n": -1}, 1],
		[{"c": C.WILD, "k": K.WILD, "n": -1}, 0], [{"c": C.PURPLE, "k": K.SKIP_EVERYONE, "n": -1}, 1],
		[{"c": C.YELLOW, "k": K.REVERSE, "n": -1}, 0], [{"c": C.PINK, "k": K.NUMBER, "n": 9}, 1],
		[{"c": C.BLUE, "k": K.DRAW_ONE, "n": -1}, 0], [{"c": C.WILD, "k": K.WILD_DRAW_COLOR, "n": -1}, 1],
	]
	var spots := [Vector2(0.08, 0.18), Vector2(0.2, 0.62), Vector2(0.86, 0.2), Vector2(0.78, 0.64),
		Vector2(0.32, 0.12), Vector2(0.66, 0.1), Vector2(0.06, 0.78), Vector2(0.92, 0.8)]
	for i in faces.size():
		var cv := CardView.new(170 if i < 4 else 120)
		cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		deck_layer.add_child(cv)
		cv.face = faces[i][0]
		cv.side = faces[i][1]
		cv.pivot_offset = cv.size / 2.0
		cv.set_meta("spot", spots[i])
		cv.set_meta("phase", randf() * TAU)
		cv.modulate.a = 0.9 if i < 4 else 0.6
		_cards.append(cv)

	var root := UiKit.vbox(26)
	root.alignment = BoxContainer.ALIGNMENT_CENTER
	m.add_child(root)
	_logo = UiKit.label("FLIPSIDE", 190, Color.WHITE)
	_logo.add_theme_font_override("font", CardView.card_font())
	_logo.add_theme_constant_override("outline_size", 36)
	_logo.add_theme_color_override("font_outline_color", Color("#ff5b3a"))
	_logo.add_theme_constant_override("shadow_offset_y", 14)
	_logo.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.5))
	root.add_child(_logo)
	var sub := UiKit.label(tr("MENU_TAGLINE"), 34, UiKit.MUTED)
	root.add_child(sub)
	root.add_child(UiKit.spacer(false, false))

	var buttons := UiKit.vbox(20)
	buttons.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	buttons.custom_minimum_size.x = 620
	root.add_child(buttons)
	var play := UiKit.button(tr("PLAY_ONLINE"), UiKit.ACCENT)
	play.custom_minimum_size.y = 130
	play.add_theme_font_size_override("font_size", 50)
	play.pressed.connect(func() -> void: get_tree().change_scene_to_file(ONLINE_SCENE))
	buttons.add_child(play)
	var settings := UiKit.button(tr("SETTINGS"), UiKit.PRIMARY)
	settings.custom_minimum_size.y = 100
	settings.pressed.connect(func() -> void: _settings.visible = true)
	buttons.add_child(settings)

	var version := UiKit.label("v" + str(ProjectSettings.get_setting("application/config/version")), 22, UiKit.MUTED)
	version.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 24)
	add_child(version)

	_settings = SettingsPanel.new()
	add_child(_settings)

	# Entrance: logo drops in, buttons fade up.
	_logo.pivot_offset = Vector2(_logo.size.x / 2.0, _logo.size.y / 2.0)
	_logo.scale = Vector2(0.3, 0.3)
	_logo.modulate.a = 0.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_logo, "scale", Vector2.ONE, 0.7).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_logo, "modulate:a", 1.0, 0.4)
	buttons.modulate.a = 0.0
	tw.tween_property(buttons, "modulate:a", 1.0, 0.6).set_delay(0.4)
	get_tree().create_timer(4.0).timeout.connect(_flip_logo)


func _process(delta: float) -> void:
	_t += delta
	var vp := get_viewport_rect().size
	for cv in _cards:
		var spot: Vector2 = cv.get_meta("spot")
		var ph: float = cv.get_meta("phase")
		cv.position = spot * vp - cv.size / 2.0 + Vector2(sin(_t * 0.4 + ph) * 18.0, cos(_t * 0.5 + ph) * 22.0)
		cv.rotation = sin(_t * 0.3 + ph) * 0.25
		cv.tilt_y = sin(_t * 0.6 + ph) * 28.0
		cv.tilt_x = cos(_t * 0.5 + ph) * 14.0
	if _logo.size.x > 0.0:
		_logo.pivot_offset = _logo.size / 2.0


## The logo turns over like a card, and the whole menu switches side.
func _flip_logo() -> void:
	if not is_inside_tree():
		return
	_logo_dark = not _logo_dark
	var tw := create_tween()
	tw.tween_property(_logo, "scale:y", 0.0, 0.18).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void:
		_logo.add_theme_color_override("font_outline_color", Color("#8a4dff") if _logo_dark else Color("#ff5b3a"))
		AudioManager.play("deal", -6.0))
	tw.tween_property(_logo, "scale:y", 1.0, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	create_tween().tween_property(_bg, "side_blend", 1.0 if _logo_dark else 0.0, 0.8)
	for cv in _cards:
		cv.flip_to(cv.face, cv.side, 0.5, randf() * 0.3)
	get_tree().create_timer(5.0).timeout.connect(_flip_logo)
