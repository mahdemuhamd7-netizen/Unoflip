extends Control
## Room lobby: players, connection status, code, invite, start, kick, leave.

const MENU_SCENE := "res://scenes/multiplayer/online_menu.tscn"
const TABLE_SCENE := "res://scenes/game/online_table.tscn"

var _title: Label
var _code_label: Label
var _count_label: Label
var _status_label: Label
var _grid: GridContainer
var _start_btn: Button
var _bot_btn: Button
var _bot_menu: HBoxContainer
var _chat_row: HBoxContainer
var _bubbles := {} # key -> Label


func _ready() -> void:
	var m := UiKit.setup_screen(self)
	AudioManager.play_music("menu")
	var root := UiKit.vbox(24)
	m.add_child(root)

	var header := UiKit.hbox(24)
	root.add_child(header)
	var leave := UiKit.button(tr("LEAVE_ROOM"), UiKit.BAD, 220)
	leave.pressed.connect(func() -> void: Net.leave_room())
	header.add_child(leave)
	_title = UiKit.label("", 44, UiKit.TEXT, HORIZONTAL_ALIGNMENT_LEFT)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	var code_panel := UiKit.card_panel(UiKit.SURFACE_STRONG, 20)
	var code_row := UiKit.hbox(14)
	code_panel.add_child(code_row)
	code_row.add_child(UiKit.label(tr("ROOM_CODE"), 24, UiKit.MUTED))
	_code_label = UiKit.label("", 46, UiKit.ACCENT)
	code_row.add_child(_code_label)
	var copy := UiKit.button(tr("COPY"), UiKit.SURFACE_STRONG, 120)
	copy.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(str(Net.room.get("code", "")))
		UiKit.toast(self, tr("COPIED"), UiKit.GOOD))
	code_row.add_child(copy)
	header.add_child(code_panel)

	var info := UiKit.hbox()
	_count_label = UiKit.label("", 30, UiKit.MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	info.add_child(_count_label)
	info.add_child(UiKit.spacer())
	_status_label = UiKit.label("", 30, UiKit.WARN)
	info.add_child(_status_label)
	root.add_child(info)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = 5
	_grid.add_theme_constant_override("h_separation", 22)
	_grid.add_theme_constant_override("v_separation", 22)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_grid)

	_chat_row = UiKit.hbox(10)
	_chat_row.alignment = BoxContainer.ALIGNMENT_CENTER
	for i in Protocol.EMOJIS.size():
		var b := UiKit.emoji_button(i, 80)
		var id := i
		b.pressed.connect(func() -> void: Net.send_chat("emoji", id))
		_chat_row.add_child(b)
	root.add_child(_chat_row)

	_bot_menu = UiKit.hbox(12)
	_bot_menu.alignment = BoxContainer.ALIGNMENT_CENTER
	_bot_menu.visible = false
	for i in 4:
		var b := UiKit.button(tr(AiPlayer.LEVEL_KEYS[i]), UiKit.PRIMARY, 220)
		var lvl := i
		b.pressed.connect(func() -> void:
			Net.add_bot(lvl)
			_bot_menu.visible = false)
		_bot_menu.add_child(b)
	root.add_child(_bot_menu)
	var footer := UiKit.hbox(24)
	root.add_child(footer)
	var invite := UiKit.button(tr("INVITE_FRIENDS"), UiKit.PRIMARY)
	invite.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	invite.pressed.connect(_invite)
	footer.add_child(invite)
	_bot_btn = UiKit.button(tr("ADD_BOT"), UiKit.SURFACE_STRONG)
	_bot_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bot_btn.pressed.connect(func() -> void: _bot_menu.visible = not _bot_menu.visible)
	footer.add_child(_bot_btn)
	_start_btn = UiKit.button(tr("START_GAME"), UiKit.ACCENT)
	_start_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_start_btn.add_theme_font_size_override("font_size", 40)
	_start_btn.pressed.connect(func() -> void: Net.start_game())
	footer.add_child(_start_btn)

	Net.room_updated.connect(_render)
	Net.left_room.connect(_on_left)
	Net.match_updated.connect(_on_match)
	Net.server_error.connect(func(code: String, _r: String) -> void: UiKit.toast(self, tr(code)))
	Net.chat_received.connect(_on_chat)
	Net.state_changed.connect(func(_s: int) -> void: _render(Net.room))
	if Net.in_match():
		_go(TABLE_SCENE)
		return
	if not Net.in_room():
		_go(MENU_SCENE)
		return
	_render(Net.room)


func _process(_dt: float) -> void:
	var r := Net.room
	if bool(r.get("quick", false)) and not bool(r.get("in_match", false)):
		var left := float(r.get("quick_starts_in", -1.0))
		_status_label.text = tr("SEARCHING_PLAYERS") if left < 0 else tr("QUICK_STARTS_IN") % ceili(left)


var _last_count := -1


func _render(room: Dictionary) -> void:
	if room.is_empty():
		return
	var count: int = room.get("members", []).size()
	if _last_count != -1 and count != _last_count:
		AudioManager.play("join" if count > _last_count else "leave")
	_last_count = count
	_title.text = str(room.get("name", ""))
	_code_label.text = str(room.get("code", ""))
	var members: Array = room.get("members", [])
	_count_label.text = tr("PLAYERS_COUNT") % [members.size(), int(room.get("max_players", 0))]
	if not Net.is_online():
		_status_label.text = tr("NET_RECONNECTING")
	elif bool(room.get("match_finished", false)):
		_status_label.text = tr("MATCH_FINISHED_REMATCH")
	elif not bool(room.get("quick", false)):
		if not Net.is_host():
			_status_label.text = tr("WAITING_FOR_HOST")
		else:
			_status_label.text = tr("HOST_KEEP_OPEN") if Net.relay else ""
	for c in _grid.get_children():
		c.queue_free()
	_bubbles.clear()
	var connected := 0
	for p in members:
		if bool(p["connected"]):
			connected += 1
		_grid.add_child(_player_card(p))
	var quick := bool(room.get("quick", false))
	_start_btn.visible = Net.is_host() and not quick
	_bot_btn.visible = Net.is_host() and not quick and members.size() < int(room.get("max_players", 0))
	_start_btn.disabled = connected < 2 or not Net.is_online()
	_start_btn.text = tr("REMATCH") if bool(room.get("match_finished", false)) else tr("START_GAME")


func _player_card(p: Dictionary) -> Control:
	var panel := UiKit.card_panel(UiKit.SURFACE_STRONG if str(p["key"]) != Net.key else Color(UiKit.PRIMARY, 0.35), 22)
	panel.custom_minimum_size = Vector2(300, 300)
	var v := UiKit.vbox(10)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(v)
	var av := AvatarView.new(130)
	av.avatar = int(p["avatar"])
	av.player_name = str(p["name"])
	av.connected = bool(p["connected"])
	av.bot = bool(p.get("bot", false))
	av.host = bool(p.get("host", false))
	av.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(av)
	var name_l := UiKit.label(str(p["name"]), 30)
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(name_l)
	if bool(p.get("bot", false)):
		v.add_child(UiKit.label(tr("BOT_LEVEL") % tr(AiPlayer.LEVEL_KEYS[clampi(int(p.get("level", 1)), 0, 3)]), 22, UiKit.MUTED))
	else:
		v.add_child(UiKit.label(tr("ONLINE") if bool(p["connected"]) else tr("NET_RECONNECTING"), 22, UiKit.GOOD if bool(p["connected"]) else UiKit.WARN))
	var bubble := UiKit.label("", 34, UiKit.ACCENT)
	v.add_child(bubble)
	_bubbles[str(p["key"])] = bubble
	var key := str(p["key"])
	if Net.is_host() and key != Net.key and not bool(Net.room.get("quick", false)):
		var kick := UiKit.button(tr("KICK"), UiKit.BAD)
		kick.custom_minimum_size.y = 60
		kick.add_theme_font_size_override("font_size", 24)
		kick.pressed.connect(func() -> void: Net.kick(key))
		v.add_child(kick)
	return panel


func _on_chat(from: String, kind: String, id: int) -> void:
	var l: Label = _bubbles.get(from)
	if l == null:
		return
	if kind == "emoji":
		AudioManager.play("chat")
		UiKit.pop_emoji(self, id, l.get_global_rect().grow(30))
		return
	l.text = tr(Protocol.QUICK_CHAT[id])
	var tw := l.create_tween()
	l.modulate.a = 1.0
	tw.tween_interval(2.5)
	tw.tween_property(l, "modulate:a", 0.0, 0.5)
	AudioManager.play("chat")


func _invite() -> void:
	var code := str(Net.room.get("code", ""))
	var text := tr("INVITE_TEXT") % code
	DisplayServer.clipboard_set(text)
	UiKit.toast(self, tr("INVITE_COPIED"), UiKit.GOOD)
	# Opens the system share target for WhatsApp (installed on most phones
	# in the region); the text is also on the clipboard for any other app.
	OS.shell_open("https://wa.me/?text=" + text.uri_encode())


func _on_left(reason: String) -> void:
	if reason == "kicked":
		GameSettings.set_meta("pending_toast", "KICKED_FROM_ROOM")
	_go(MENU_SCENE)


func _on_match(_e: Array, _v: Dictionary, _f: bool) -> void:
	if Net.in_match():
		_go(TABLE_SCENE)


func _go(scene: String) -> void:
	get_tree().call_deferred("change_scene_to_file", scene)
