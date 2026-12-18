extends Control
## Online hub: profile, Quick Match, create room, join by code, public rooms.

const LOBBY_SCENE := "res://scenes/multiplayer/lobby.tscn"
const TABLE_SCENE := "res://scenes/game/online_table.tscn"

var _status_dot: ColorRect
var _status_label: Label
var _name_edit: LineEdit
var _avatar: AvatarView
var _code_edit: LineEdit
var _rooms_box: VBoxContainer
var _server_edit: LineEdit
var _create_dialog: Panel
var _room_name_edit: LineEdit
var _max_spin: SpinBox
var _public_check: CheckButton
var _action_buttons: Array[Button] = []


func _ready() -> void:
	var m := UiKit.setup_screen(self)
	AudioManager.play_music("menu")
	var root := UiKit.vbox(24)
	m.add_child(root)

	# Header
	var header := UiKit.hbox()
	root.add_child(header)
	var back := UiKit.button(tr("BACK"), UiKit.SURFACE_STRONG, 160)
	back.pressed.connect(func() -> void:
		if not Net.in_room():
			get_tree().change_scene_to_file("res://scenes/main_menu/main_menu.tscn"))
	header.add_child(back)
	var title := UiKit.label(tr("ONLINE_TITLE"), 54, UiKit.TEXT, HORIZONTAL_ALIGNMENT_LEFT)
	header.add_child(title)
	header.add_child(UiKit.spacer())
	var chip := UiKit.card_panel(UiKit.SURFACE, 30)
	var chip_row := UiKit.hbox(12)
	chip.add_child(chip_row)
	_status_dot = ColorRect.new()
	_status_dot.custom_minimum_size = Vector2(20, 20)
	chip_row.add_child(_status_dot)
	_status_label = UiKit.label("", 26, UiKit.MUTED)
	chip_row.add_child(_status_label)
	header.add_child(chip)

	var cols := UiKit.hbox(28)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(cols)

	# Left: profile + server
	var left := UiKit.card_panel()
	left.custom_minimum_size.x = 440
	cols.add_child(left)
	var lv := UiKit.vbox(18)
	left.add_child(lv)
	lv.add_child(UiKit.label(tr("PROFILE"), 34, UiKit.ACCENT))
	var av_row := UiKit.hbox()
	av_row.alignment = BoxContainer.ALIGNMENT_CENTER
	var prev := UiKit.button("‹", UiKit.SURFACE_STRONG, 70)
	_avatar = AvatarView.new(150)
	var next := UiKit.button("›", UiKit.SURFACE_STRONG, 70)
	prev.add_theme_font_size_override("font_size", 56)
	next.add_theme_font_size_override("font_size", 56)
	av_row.add_child(prev)
	av_row.add_child(_avatar)
	av_row.add_child(next)
	lv.add_child(av_row)
	prev.pressed.connect(func() -> void: _change_avatar(-1))
	next.pressed.connect(func() -> void: _change_avatar(1))
	_avatar.pressed.connect(func() -> void: _change_avatar(1))
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = tr("YOUR_NAME")
	_name_edit.max_length = Protocol.MAX_NAME_LENGTH
	_name_edit.custom_minimum_size.y = 80
	_name_edit.text_submitted.connect(func(_t: String) -> void: _save_profile())
	_name_edit.focus_exited.connect(_save_profile)
	lv.add_child(_name_edit)
	lv.add_child(UiKit.spacer(false, true))
	lv.add_child(UiKit.label(tr("SERVER_ADDRESS"), 22, UiKit.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	_server_edit = LineEdit.new()
	_server_edit.add_theme_font_size_override("font_size", 22)
	_server_edit.text_submitted.connect(func(t: String) -> void: _apply_server(t))
	lv.add_child(_server_edit)

	# Middle: play buttons
	var mid := UiKit.vbox(22)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(mid)
	var quick := UiKit.button(tr("QUICK_MATCH"), UiKit.ACCENT)
	quick.custom_minimum_size.y = 130
	quick.add_theme_font_size_override("font_size", 44)
	quick.pressed.connect(func() -> void: Net.quick_match())
	mid.add_child(quick)
	var create := UiKit.button(tr("CREATE_ROOM"))
	create.custom_minimum_size.y = 110
	create.pressed.connect(func() -> void: _create_dialog.visible = true)
	mid.add_child(create)
	var join_panel := UiKit.card_panel()
	var join_row := UiKit.hbox()
	join_panel.add_child(join_row)
	_code_edit = LineEdit.new()
	_code_edit.placeholder_text = tr("ROOM_CODE")
	_code_edit.max_length = Protocol.ROOM_CODE_LENGTH
	_code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code_edit.custom_minimum_size.y = 84
	_code_edit.add_theme_font_size_override("font_size", 40)
	_code_edit.text_changed.connect(func(t: String) -> void:
		var caret := _code_edit.caret_column
		_code_edit.text = t.to_upper()
		_code_edit.caret_column = caret)
	_code_edit.text_submitted.connect(func(_t: String) -> void: _join())
	join_row.add_child(_code_edit)
	var join_btn := UiKit.button(tr("JOIN"), UiKit.GOOD, 200)
	join_btn.pressed.connect(_join)
	join_row.add_child(join_btn)
	mid.add_child(join_panel)
	_action_buttons = [quick, create, join_btn]

	# Right: public rooms
	var right := UiKit.card_panel()
	right.custom_minimum_size.x = 560
	cols.add_child(right)
	var rv := UiKit.vbox(14)
	right.add_child(rv)
	var rh := UiKit.hbox()
	rh.add_child(UiKit.label(tr("PUBLIC_ROOMS"), 34, UiKit.ACCENT, HORIZONTAL_ALIGNMENT_LEFT))
	rh.add_child(UiKit.spacer())
	var refresh := UiKit.button("⟳", UiKit.SURFACE_STRONG, 84)
	refresh.pressed.connect(func() -> void: Net.list_rooms())
	rh.add_child(refresh)
	rv.add_child(rh)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rv.add_child(scroll)
	_rooms_box = UiKit.vbox(10)
	_rooms_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_rooms_box)

	_build_create_dialog()

	_name_edit.text = Net.display_name
	_avatar.avatar = Net.avatar
	_avatar.player_name = Net.display_name
	var su := GameSettings.server_url()
	_server_edit.text = "" if su.begins_with("relay") else su
	_server_edit.placeholder_text = tr("SERVER_RELAY_HINT")

	Net.state_changed.connect(_on_state)
	Net.room_updated.connect(_on_room)
	Net.room_list_received.connect(_on_rooms)
	Net.match_updated.connect(_on_match)
	Net.server_error.connect(_on_error)
	Net.welcomed.connect(func(_k: String) -> void: Net.list_rooms())
	if Net.is_local():
		Net.disconnect_from_server()
	_on_state(Net.state)
	if GameSettings.has_meta("pending_toast"):
		UiKit.toast(self, tr(str(GameSettings.get_meta("pending_toast"))))
		GameSettings.remove_meta("pending_toast")
	if Net.state == NetSession.State.OFFLINE:
		Net.connect_to_server(GameSettings.server_url())
	elif Net.is_online():
		Net.list_rooms()
	# Back from a lost connection / app restart straight into the room.
	if Net.in_match():
		_go(TABLE_SCENE)
	elif Net.in_room():
		_go(LOBBY_SCENE)


func _build_create_dialog() -> void:
	_create_dialog = Panel.new()
	_create_dialog.visible = false
	_create_dialog.custom_minimum_size = Vector2(760, 560)
	add_child(_create_dialog)
	_create_dialog.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 36)
	_create_dialog.add_child(m)
	var v := UiKit.vbox(20)
	m.add_child(v)
	v.add_child(UiKit.label(tr("CREATE_ROOM"), 42, UiKit.ACCENT))
	_room_name_edit = LineEdit.new()
	_room_name_edit.placeholder_text = tr("ROOM_NAME")
	_room_name_edit.max_length = Protocol.MAX_ROOM_NAME_LENGTH
	_room_name_edit.custom_minimum_size.y = 80
	v.add_child(_room_name_edit)
	var row := UiKit.hbox()
	row.add_child(UiKit.label(tr("MAX_PLAYERS"), 30, UiKit.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
	row.add_child(UiKit.spacer())
	_max_spin = SpinBox.new()
	_max_spin.min_value = 2
	_max_spin.max_value = 10
	_max_spin.value = 4
	_max_spin.custom_minimum_size = Vector2(200, 70)
	row.add_child(_max_spin)
	v.add_child(row)
	_public_check = CheckButton.new()
	_public_check.text = tr("PUBLIC_ROOM")
	v.add_child(_public_check)
	v.add_child(UiKit.spacer(false, true))
	var btns := UiKit.hbox()
	var cancel := UiKit.button(tr("CANCEL"), UiKit.SURFACE_STRONG)
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel.pressed.connect(func() -> void: _create_dialog.visible = false)
	var ok := UiKit.button(tr("CREATE"), UiKit.ACCENT)
	ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ok.pressed.connect(func() -> void:
		_create_dialog.visible = false
		Net.create_room(_room_name_edit.text, int(_max_spin.value), _public_check.button_pressed))
	btns.add_child(cancel)
	btns.add_child(ok)
	v.add_child(btns)


func _change_avatar(step: int) -> void:
	_avatar.avatar = posmod(_avatar.avatar + step, Protocol.AVATAR_COUNT)
	_save_profile()


func _save_profile() -> void:
	var n := _name_edit.text.strip_edges()
	if n == "":
		n = Net.display_name
	_avatar.player_name = n
	if n != Net.display_name or _avatar.avatar != Net.avatar:
		Net.set_profile(n, _avatar.avatar)


func _apply_server(url: String) -> void:
	GameSettings.set_value("network", "server_url", url.strip_edges())
	Net.connect_to_server(GameSettings.server_url())


func _join() -> void:
	var code := _code_edit.text.strip_edges().to_upper()
	if code.length() != Protocol.ROOM_CODE_LENGTH:
		UiKit.toast(self, tr("NET_ERR_ROOM_NOT_FOUND"))
		return
	Net.join_room(code)


func _on_state(state: int) -> void:
	var texts := {
		NetSession.State.OFFLINE: ["NET_OFFLINE", UiKit.BAD],
		NetSession.State.CONNECTING: ["NET_CONNECTING", UiKit.WARN],
		NetSession.State.RECONNECTING: ["NET_RECONNECTING", UiKit.WARN],
		NetSession.State.ONLINE: ["NET_ONLINE", UiKit.GOOD],
	}
	_status_label.text = tr(texts[state][0])
	_status_dot.color = texts[state][1]
	for b in _action_buttons:
		b.disabled = state != NetSession.State.ONLINE


func _on_rooms(rooms: Array) -> void:
	for c in _rooms_box.get_children():
		c.queue_free()
	if rooms.is_empty():
		_rooms_box.add_child(UiKit.label(tr("NO_PUBLIC_ROOMS"), 26, UiKit.MUTED))
		return
	for r in rooms:
		var p := UiKit.card_panel(UiKit.SURFACE_STRONG, 18)
		var row := UiKit.hbox()
		p.add_child(row)
		var info := UiKit.vbox(0)
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_child(UiKit.label(str(r["name"]), 28, UiKit.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
		info.add_child(UiKit.label("%d / %d" % [int(r["players"]), int(r["max_players"])], 22, UiKit.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
		row.add_child(info)
		var code := str(r["code"])
		var b := UiKit.button(tr("JOIN"), UiKit.GOOD, 150)
		b.pressed.connect(func() -> void: Net.join_room(code))
		row.add_child(b)
		_rooms_box.add_child(p)


func _on_room(_room: Dictionary) -> void:
	_go(LOBBY_SCENE)


func _on_match(_e: Array, _v: Dictionary, _f: bool) -> void:
	_go(TABLE_SCENE)


func _on_error(code: String, _req: String) -> void:
	UiKit.toast(self, tr(code))


func _go(scene: String) -> void:
	get_tree().call_deferred("change_scene_to_file", scene)
