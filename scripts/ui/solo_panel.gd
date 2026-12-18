class_name SoloPanel
extends Panel
## "Play vs computer" setup: number of opponents and difficulty, then starts
## an offline match on this phone (no internet needed).

signal start_requested(opponents: int, level: int)

var _opponents := 2
var _level := AiPlayer.Level.NORMAL
var _count_label: Label
var _level_buttons: Array[Button] = []


func _init() -> void:
	custom_minimum_size = Vector2(1000, 640)
	visible = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	for s in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + s, 40)
	add_child(m)
	var v := UiKit.vbox(26)
	m.add_child(v)
	v.add_child(UiKit.label(tr("PLAY_VS_AI"), 48, UiKit.ACCENT))

	var row := UiKit.hbox(20)
	row.add_child(UiKit.label(tr("OPPONENTS"), 32, UiKit.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
	row.add_child(UiKit.spacer())
	var minus := UiKit.button("−", UiKit.SURFACE_STRONG, 90)
	minus.pressed.connect(func() -> void: _set_count(_opponents - 1))
	row.add_child(minus)
	_count_label = UiKit.label("", 46, UiKit.ACCENT)
	_count_label.custom_minimum_size.x = 80
	row.add_child(_count_label)
	var plus := UiKit.button("+", UiKit.SURFACE_STRONG, 90)
	plus.pressed.connect(func() -> void: _set_count(_opponents + 1))
	row.add_child(plus)
	v.add_child(row)

	v.add_child(UiKit.label(tr("DIFFICULTY"), 32, UiKit.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
	var levels := UiKit.hbox(14)
	for i in 4:
		var b := UiKit.button(tr(AiPlayer.LEVEL_KEYS[i]), UiKit.SURFACE_STRONG)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var lvl := i
		b.pressed.connect(func() -> void: _set_level(lvl))
		levels.add_child(b)
		_level_buttons.append(b)
	v.add_child(levels)
	v.add_child(UiKit.spacer(false, true))

	var btns := UiKit.hbox()
	var cancel := UiKit.button(tr("CANCEL"), UiKit.SURFACE_STRONG)
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel.pressed.connect(func() -> void: visible = false)
	btns.add_child(cancel)
	var go := UiKit.button(tr("START_GAME"), UiKit.ACCENT)
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	go.add_theme_font_size_override("font_size", 40)
	go.pressed.connect(func() -> void:
		visible = false
		start_requested.emit(_opponents, _level))
	btns.add_child(go)
	v.add_child(btns)
	_set_count(_opponents)
	_set_level(_level)


func _set_count(n: int) -> void:
	_opponents = clampi(n, 1, 4)
	_count_label.text = str(_opponents)


func _set_level(l: int) -> void:
	_level = l
	for i in _level_buttons.size():
		var b := _level_buttons[i]
		var col := UiKit.ACCENT if i == l else UiKit.SURFACE_STRONG
		for st in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(st, UiKit.style(col if st == "normal" else col.lightened(0.1), 18))
		b.add_theme_color_override("font_color", Color("#1b1430") if i == l else UiKit.TEXT)
