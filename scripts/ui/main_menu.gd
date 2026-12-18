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
var _solo: SoloPanel
const TABLE_SCENE := "res://scenes/game/online_table.tscn"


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
	var spots := [Vector2(0.08, 0.3), Vector2(0.2, 0.62), Vector2(0.9, 0.45), Vector2(0.78, 0.7),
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
	var solo := UiKit.button(tr("PLAY_VS_AI"), UiKit.ACCENT)
	solo.custom_minimum_size.y = 120
	solo.add_theme_font_size_override("font_size", 46)
	solo.pressed.connect(func() -> void: _solo.visible = true)
	buttons.add_child(solo)
	var play := UiKit.button(tr("PLAY_ONLINE"), UiKit.GOOD)
	play.custom_minimum_size.y = 110
	play.add_theme_font_size_override("font_size", 42)
	play.pressed.connect(_go_online)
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
	_solo = SoloPanel.new()
	add_child(_solo)
	_solo.start_requested.connect(_start_solo)
	var chip := _profile_chip()
	add_child(chip)
	chip.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT, Control.PRESET_MODE_MINSIZE, 28)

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


func _go_online() -> void:
	if Net.is_local():
		Net.disconnect_from_server()
	get_tree().change_scene_to_file(ONLINE_SCENE)


## Offline match: this phone hosts the game and the AI players.
func _start_solo(opponents: int, level: int) -> void:
	Net.disconnect_from_server()
	Net.connect_to_server("local://")
	Net.create_room(tr("PLAY_VS_AI"), opponents + 1, false)
	var ok := await _wait(func() -> bool: return Net.in_room(), 5.0)
	if not ok:
		UiKit.toast(self, tr("NET_ERR_BAD_MESSAGE"))
		return
	for i in opponents:
		Net.add_bot(level)
	await _wait(func() -> bool: return Net.room.get("members", []).size() == opponents + 1, 5.0)
	Net.start_game()
	if await _wait(func() -> bool: return Net.in_match(), 5.0):
		get_tree().change_scene_to_file(TABLE_SCENE)


func _wait(cond: Callable, timeout: float) -> bool:
	var end := Time.get_ticks_msec() + int(timeout * 1000)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await get_tree().process_frame
	return false


## Top corner: avatar, name, level with XP bar, wins and streak.
func _profile_chip() -> Control:
	var p := UiKit.card_panel(Color(0.04, 0.03, 0.1, 0.82), 26)
	var row := UiKit.hbox(18)
	p.add_child(row)
	var av := AvatarView.new(96)
	av.avatar = Net.avatar
	av.player_name = Net.display_name
	row.add_child(av)
	var v := UiKit.vbox(4)
	row.add_child(v)
	var top := UiKit.hbox(12)
	top.add_child(UiKit.label(Net.display_name, 30, UiKit.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
	top.add_child(UiKit.label(tr("LEVEL_N") % Profile.level(), 26, UiKit.ACCENT, HORIZONTAL_ALIGNMENT_LEFT))
	v.add_child(top)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(300, 14)
	bar.max_value = 1.0
	bar.value = Profile.level_progress()
	v.add_child(bar)
	v.add_child(UiKit.label(tr("STATS_LINE") % [Profile.wins, Profile.games, Profile.best_streak], 22, UiKit.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	return p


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
