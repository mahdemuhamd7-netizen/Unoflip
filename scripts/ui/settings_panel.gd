class_name SettingsPanel
extends Panel
## Settings overlay used by the main menu: music / sound volume, vibration,
## effects quality and language. Every control writes to GameSettings.

signal closed


func _init() -> void:
	custom_minimum_size = Vector2(980, 760)
	visible = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	for s in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + s, 40)
	add_child(m)
	var v := UiKit.vbox(22)
	m.add_child(v)
	v.add_child(UiKit.label(tr("SETTINGS"), 48, UiKit.ACCENT))
	v.add_child(_slider_row("SET_MUSIC", "audio", "music"))
	v.add_child(_slider_row("SET_SOUNDS", "audio", "sfx"))
	v.add_child(_toggle_row("SET_VIBRATION", "haptics", "vibration"))
	v.add_child(_toggle_row("SET_EFFECTS", "graphics", "particles"))
	var lang := UiKit.hbox()
	lang.add_child(UiKit.label(tr("SET_LANGUAGE"), 32, UiKit.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
	lang.add_child(UiKit.spacer())
	for code in ["ar", "en"]:
		var b := UiKit.button("العربية" if code == "ar" else "English",
			UiKit.ACCENT if str(GameSettings.get_value("general", "language")) == code else UiKit.SURFACE_STRONG, 220)
		var c: String = code
		b.pressed.connect(func() -> void:
			if str(GameSettings.get_value("general", "language")) != c:
				GameSettings.set_value("general", "language", c)
				get_tree().reload_current_scene())
		lang.add_child(b)
	v.add_child(lang)
	v.add_child(UiKit.spacer(false, true))
	var close := UiKit.button(tr("CLOSE"), UiKit.PRIMARY)
	close.pressed.connect(func() -> void:
		visible = false
		closed.emit())
	v.add_child(close)


func _slider_row(label_key: String, section: String, key: String) -> Control:
	var row := UiKit.hbox()
	var l := UiKit.label(tr(label_key), 32, UiKit.TEXT, HORIZONTAL_ALIGNMENT_LEFT)
	l.custom_minimum_size.x = 280
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = float(GameSettings.get_value(section, key))
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.custom_minimum_size.y = 60
	s.value_changed.connect(func(val: float) -> void: GameSettings.set_value(section, key, val))
	row.add_child(s)
	return row


func _toggle_row(label_key: String, section: String, key: String) -> Control:
	var row := UiKit.hbox()
	row.add_child(UiKit.label(tr(label_key), 32, UiKit.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
	row.add_child(UiKit.spacer())
	var c := CheckButton.new()
	c.button_pressed = bool(GameSettings.get_value(section, key))
	c.toggled.connect(func(on: bool) -> void: GameSettings.set_value(section, key, on))
	row.add_child(c)
	return row
