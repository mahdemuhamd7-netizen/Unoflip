extends Control
## Online game table. Renders only what the server sends (the player's own
## view) and sends intents back. Never decides rules on its own: playable
## cards come from the server's "legal" list.

const LOBBY_SCENE := "res://scenes/multiplayer/lobby.tscn"
const MENU_SCENE := "res://scenes/multiplayer/online_menu.tscn"
const C := CardDefs.CardColor

var _bg: BackgroundView
var _opponents: HBoxContainer
var _draw_card: CardView
var _discard_card: CardView
var _color_ring: Panel
var _side_label: Label
var _dir_label: Label
var _turn_label: Label
var _timer_bar: ProgressBar
var _log_label: Label
var _hand_box: HBoxContainer
var _draw_btn: Button
var _pass_btn: Button
var _last_btn: Button
var _conn_label: Label
var _color_picker: Panel
var _color_row: HBoxContainer
var _chat_panel: Panel
var _result_panel: Panel
var _result_title: Label
var _result_body: Label
var _result_btn: Button

var _view: Dictionary = {}
var _pending_wild: int = -1
var _seat_widgets := {} # seat -> {avatar, count, backs, bubble, tag, catch}
var _last_side := -1
var _log_lines: Array[String] = []


func _ready() -> void:
	var m := UiKit.setup_screen(self)
	_bg = get_child(0) as BackgroundView
	var root := UiKit.vbox(14)
	m.add_child(root)

	# Top bar
	var top := UiKit.hbox()
	root.add_child(top)
	var leave := UiKit.button(tr("LEAVE"), UiKit.BAD, 170)
	leave.custom_minimum_size.y = 70
	leave.pressed.connect(_confirm_leave)
	top.add_child(leave)
	_side_label = UiKit.label("", 28, UiKit.ACCENT)
	top.add_child(_side_label)
	top.add_child(UiKit.spacer())
	_conn_label = UiKit.label("", 24, UiKit.MUTED)
	top.add_child(_conn_label)
	var chat_btn := UiKit.button("💬 " + tr("CHAT"), UiKit.SURFACE_STRONG, 160)
	chat_btn.custom_minimum_size.y = 70
	chat_btn.pressed.connect(func() -> void: _chat_panel.visible = not _chat_panel.visible)
	top.add_child(chat_btn)

	# Opponents
	_opponents = UiKit.hbox(18)
	_opponents.alignment = BoxContainer.ALIGNMENT_CENTER
	_opponents.custom_minimum_size.y = 230
	root.add_child(_opponents)

	# Center: piles + info
	var center := UiKit.hbox(40)
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(center)
	_draw_card = CardView.new(150)
	_draw_card.interactive = true
	_draw_card.pressed.connect(func(_id: int) -> void: _send_type(GameAction.DRAW))
	center.add_child(_draw_card)
	var ring_holder := CenterContainer.new()
	_color_ring = Panel.new()
	_color_ring.custom_minimum_size = Vector2(250, 300)
	ring_holder.add_child(_color_ring)
	var ring_center := CenterContainer.new()
	ring_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_color_ring.add_child(ring_center)
	_discard_card = CardView.new(170)
	ring_center.add_child(_discard_card)
	center.add_child(ring_holder)
	var info := UiKit.vbox(10)
	info.custom_minimum_size.x = 380
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	_turn_label = UiKit.label("", 40, UiKit.TEXT)
	_turn_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(_turn_label)
	_timer_bar = ProgressBar.new()
	_timer_bar.show_percentage = false
	_timer_bar.custom_minimum_size.y = 16
	info.add_child(_timer_bar)
	_dir_label = UiKit.label("", 26, UiKit.MUTED)
	info.add_child(_dir_label)
	_log_label = UiKit.label("", 22, UiKit.MUTED)
	_log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(_log_label)
	center.add_child(info)

	# Hand + actions
	var bottom := UiKit.hbox(18)
	root.add_child(bottom)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size.y = 250
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	bottom.add_child(scroll)
	_hand_box = UiKit.hbox(-30)
	_hand_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_hand_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_hand_box)
	var actions := UiKit.vbox(12)
	actions.custom_minimum_size.x = 300
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	_last_btn = UiKit.button(tr("CALL_LAST_CARD"), UiKit.BAD)
	_last_btn.add_theme_font_size_override("font_size", 34)
	_last_btn.pressed.connect(func() -> void: _send_type(GameAction.CALL_LAST_CARD))
	actions.add_child(_last_btn)
	_draw_btn = UiKit.button(tr("DRAW"), UiKit.PRIMARY)
	_draw_btn.pressed.connect(func() -> void: _send_type(GameAction.DRAW))
	actions.add_child(_draw_btn)
	_pass_btn = UiKit.button(tr("KEEP_CARD"), UiKit.SURFACE_STRONG)
	_pass_btn.pressed.connect(func() -> void: _send_type(GameAction.PASS))
	actions.add_child(_pass_btn)
	bottom.add_child(actions)

	_build_color_picker()
	_build_chat_panel()
	_build_result_panel()

	Net.match_updated.connect(_on_update)
	Net.action_rejected.connect(func(err: String) -> void:
		AudioManager.play("error")
		UiKit.toast(self, tr(err)))
	Net.chat_received.connect(_on_chat)
	Net.left_room.connect(func(_r: String) -> void: _go(MENU_SCENE))
	Net.room_updated.connect(_on_room)
	Net.state_changed.connect(func(_s: int) -> void: _update_conn())
	Net.player_status_changed.connect(func(_k: String, _c: bool, _b: bool) -> void: pass)
	_update_conn()
	if Net.view.is_empty():
		_go(LOBBY_SCENE if Net.in_room() else MENU_SCENE)
		return
	_render(Net.view)


func _process(_dt: float) -> void:
	_update_conn()
	if _view.is_empty():
		return
	var total := float(_view.get("turn_seconds", 30.0))
	var left := float(_view.get("turn_time_left", total)) - float(Time.get_ticks_msec() - int(get_meta("view_at", 0))) / 1000.0
	_timer_bar.max_value = total
	_timer_bar.value = clampf(left, 0.0, total)


# ===========================================================================
# Rendering
# ===========================================================================

func _on_update(events: Array, view: Dictionary, full: bool) -> void:
	for e in events:
		_describe(e, view)
		AudioManager.play_event(e, int(view.get("you", -1)))
	_render(view)
	if full:
		_pending_wild = -1


func _render(v: Dictionary) -> void:
	_view = v
	set_meta("view_at", Time.get_ticks_msec())
	var me := int(v["you"])
	var seats: Array = v["seats"]
	var side := int(v["side"])
	if side != _last_side:
		var tw := create_tween()
		tw.tween_property(_bg, "side_blend", 1.0 if side == CardDefs.Side.DARK else 0.0, 0.8 if _last_side != -1 else 0.0)
		_last_side = side
	_side_label.text = tr("SIDE_DARK") if side == CardDefs.Side.DARK else tr("SIDE_LIGHT")
	_dir_label.text = tr("DIR_CLOCKWISE") if int(v["direction"]) == 1 else tr("DIR_COUNTER")

	# Piles: the draw pile shows its top card's other side, like the real deck.
	_draw_card.side = CardDefs.other_side(side)
	_draw_card.face = v.get("draw_top_back", {})
	_discard_card.side = side
	_discard_card.face = v.get("top_face", {})
	var active := int(v.get("active_color", C.WILD))
	var ring := UiKit.style(Color(CardDefs.COLOR_VALUES[active], 0.35), 40, 6, CardDefs.COLOR_VALUES[active])
	_color_ring.add_theme_stylebox_override("panel", ring)

	var legal: Array = v.get("legal", [])
	var playable := {}
	var has := {}
	for a in legal:
		has[a["type"]] = true
		if a["type"] == GameAction.PLAY:
			playable[int(a["card_id"])] = true
	_draw_card.playable = has.has(GameAction.DRAW)
	_draw_btn.visible = has.has(GameAction.DRAW)
	_pass_btn.visible = has.has(GameAction.PASS)
	_last_btn.visible = has.has(GameAction.CALL_LAST_CARD)

	# Turn text
	var phase := int(v["phase"])
	var cur := int(v["current"])
	if phase == GameState.Phase.AWAITING_COLOR:
		var chooser := int(v["color_chooser"])
		_turn_label.text = tr("CHOOSE_COLOR") if chooser == me else tr("PLAYER_CHOOSING") % _seat_name(chooser)
	elif phase == GameState.Phase.ROUND_OVER or phase == GameState.Phase.GAME_OVER:
		_turn_label.text = ""
	elif cur == me:
		_turn_label.text = tr("YOUR_TURN")
	else:
		_turn_label.text = tr("PLAYER_TURN") % _seat_name(cur)
	_turn_label.add_theme_color_override("font_color", UiKit.ACCENT if cur == me else UiKit.TEXT)

	_render_opponents(v, me)
	_render_hand(seats[me].get("hand", []), playable)

	_color_picker.visible = has.has(GameAction.CHOOSE_COLOR) or _pending_wild != -1
	if _color_picker.visible:
		_fill_color_picker(side)
	if phase == GameState.Phase.GAME_OVER:
		_show_result(true)
	elif phase == GameState.Phase.ROUND_OVER:
		_show_result(false)
	else:
		_result_panel.visible = false


func _render_opponents(v: Dictionary, me: int) -> void:
	var seats: Array = v["seats"]
	var n := seats.size()
	if _opponents.get_child_count() != n - 1:
		for c in _opponents.get_children():
			c.queue_free()
		_seat_widgets.clear()
		# Seats in play order starting after me.
		for k in range(1, n):
			var seat := (me + k) % n
			_opponents.add_child(_make_seat(seat))
	var vulnerable := int(v.get("vulnerable_player", -1))
	var can_catch := false
	for a in v.get("legal", []):
		if a["type"] == GameAction.CATCH:
			can_catch = true
	for seat in _seat_widgets:
		var w: Dictionary = _seat_widgets[seat]
		var s: Dictionary = seats[seat]
		var av: AvatarView = w["avatar"]
		av.player_name = str(s["name"])
		av.avatar = int(s.get("avatar", 0))
		av.connected = bool(s.get("connected", true))
		av.bot = bool(s.get("bot", false))
		av.highlight = int(v["current"]) == seat
		av.muted = Net.muted.has(str(s.get("key", "")))
		(w["name"] as Label).text = str(s["name"])
		(w["count"] as Label).text = str(int(s["hand_count"]))
		var tag: Label = w["tag"]
		if bool(s.get("bot", false)):
			tag.text = tr("BOT_PLAYING")
			tag.add_theme_color_override("font_color", UiKit.MUTED)
		elif not bool(s.get("connected", true)):
			tag.text = tr("NET_RECONNECTING")
			tag.add_theme_color_override("font_color", UiKit.WARN)
		elif bool(s.get("called_last_card", false)) and int(s["hand_count"]) == 1:
			tag.text = tr("CALL_LAST_CARD")
			tag.add_theme_color_override("font_color", UiKit.BAD)
		else:
			tag.text = str(int(s["score"])) + " " + tr("POINTS")
			tag.add_theme_color_override("font_color", UiKit.MUTED)
		var backs: HBoxContainer = w["backs"]
		var faces: Array = s.get("backs", [])
		var shown := mini(faces.size(), 8)
		while backs.get_child_count() > shown:
			var c := backs.get_child(backs.get_child_count() - 1)
			backs.remove_child(c)
			c.queue_free()
		while backs.get_child_count() < shown:
			backs.add_child(CardView.new(34))
		for i in shown:
			var bc := backs.get_child(i) as CardView
			bc.side = CardDefs.other_side(int(v["side"]))
			bc.face = faces[i]
		(w["catch"] as Button).visible = can_catch and vulnerable == seat


func _make_seat(seat: int) -> Control:
	var p := UiKit.card_panel(UiKit.SURFACE, 22)
	p.custom_minimum_size.x = 250
	var v := UiKit.vbox(4)
	p.add_child(v)
	var row := UiKit.hbox(10)
	v.add_child(row)
	var av := AvatarView.new(84)
	row.add_child(av)
	var nv := UiKit.vbox(0)
	nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name_l := UiKit.label("", 26, UiKit.TEXT, HORIZONTAL_ALIGNMENT_LEFT)
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_l.custom_minimum_size.x = 120
	nv.add_child(name_l)
	var count := UiKit.label("", 34, UiKit.ACCENT, HORIZONTAL_ALIGNMENT_LEFT)
	nv.add_child(count)
	row.add_child(nv)
	var backs := UiKit.hbox(-14)
	v.add_child(backs)
	var tag := UiKit.label("", 20, UiKit.MUTED)
	v.add_child(tag)
	var bubble := UiKit.label("", 34, UiKit.ACCENT)
	bubble.modulate.a = 0.0
	v.add_child(bubble)
	var catch_btn := UiKit.button(tr("CATCH"), UiKit.BAD)
	catch_btn.custom_minimum_size.y = 56
	catch_btn.add_theme_font_size_override("font_size", 24)
	catch_btn.visible = false
	catch_btn.pressed.connect(func() -> void:
		Net.send_action(GameAction.catch_player(0, seat)))
	v.add_child(catch_btn)
	av.pressed.connect(func() -> void: _toggle_mute(seat))
	_seat_widgets[seat] = {"avatar": av, "name": name_l, "count": count, "backs": backs, "tag": tag, "bubble": bubble, "catch": catch_btn}
	return p


func _render_hand(hand: Array, playable: Dictionary) -> void:
	var n := hand.size()
	_hand_box.add_theme_constant_override("separation", -30 if n <= 10 else -70)
	while _hand_box.get_child_count() > n:
		var c := _hand_box.get_child(_hand_box.get_child_count() - 1)
		_hand_box.remove_child(c)
		c.queue_free()
	while _hand_box.get_child_count() < n:
		var cv := CardView.new(140)
		cv.interactive = true
		cv.pressed.connect(_on_card_pressed)
		_hand_box.add_child(cv)
	var my_turn := not playable.is_empty()
	for i in n:
		var cv: CardView = _hand_box.get_child(i)
		cv.card_id = int(hand[i]["id"])
		cv.side = int(_view["side"])
		cv.face = hand[i]["face"]
		cv.playable = playable.has(cv.card_id)
		cv.dimmed = my_turn and not cv.playable


func _on_card_pressed(id: int) -> void:
	for a in _view.get("legal", []):
		if a["type"] == GameAction.PLAY and int(a["card_id"]) == id:
			var face: Dictionary = {}
			for h in _view["seats"][int(_view["you"])]["hand"]:
				if int(h["id"]) == id:
					face = h["face"]
			if CardDefs.is_wild_kind(int(face.get("k", -1))):
				_pending_wild = id
				_color_picker.visible = true
				_fill_color_picker(int(_view["side"]))
			else:
				Net.send_action(GameAction.play(0, id))
			return
	AudioManager.play("error")


# ===========================================================================
# Panels
# ===========================================================================

func _build_color_picker() -> void:
	_color_picker = _make_overlay(Vector2(900, 380))
	var v := UiKit.vbox(24)
	_color_picker.get_child(0).add_child(v)
	v.add_child(UiKit.label(tr("CHOOSE_COLOR"), 40, UiKit.TEXT))
	_color_row = UiKit.hbox(24)
	_color_row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(_color_row)


func _fill_color_picker(side: int) -> void:
	for c in _color_row.get_children():
		c.queue_free()
	for color in CardDefs.colors_for_side(side):
		var b := UiKit.button(tr(CardDefs.color_key(color)), CardDefs.COLOR_VALUES[color], 180)
		b.custom_minimum_size.y = 160
		var col := color
		b.pressed.connect(func() -> void: _pick_color(col))
		_color_row.add_child(b)


func _pick_color(color: int) -> void:
	_color_picker.visible = false
	if _pending_wild != -1:
		Net.send_action(GameAction.play(0, _pending_wild, color))
		_pending_wild = -1
	else:
		Net.send_action(GameAction.choose_color(0, color))


func _build_chat_panel() -> void:
	_chat_panel = _make_overlay(Vector2(1100, 520))
	var v := UiKit.vbox(16)
	_chat_panel.get_child(0).add_child(v)
	var quick := GridContainer.new()
	quick.columns = 4
	quick.add_theme_constant_override("h_separation", 14)
	quick.add_theme_constant_override("v_separation", 14)
	for i in Protocol.QUICK_CHAT.size():
		var b := UiKit.button(tr(Protocol.QUICK_CHAT[i]), UiKit.SURFACE_STRONG)
		b.add_theme_font_size_override("font_size", 24)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var id := i
		b.pressed.connect(func() -> void:
			Net.send_chat("quick", id)
			_chat_panel.visible = false)
		quick.add_child(b)
	v.add_child(quick)
	var emojis := UiKit.hbox(10)
	emojis.alignment = BoxContainer.ALIGNMENT_CENTER
	for i in Protocol.EMOJIS.size():
		var b := UiKit.button(Protocol.EMOJIS[i], UiKit.SURFACE_STRONG, 84)
		var id := i
		b.pressed.connect(func() -> void:
			Net.send_chat("emoji", id)
			_chat_panel.visible = false)
		emojis.add_child(b)
	v.add_child(emojis)
	v.add_child(UiKit.label(tr("MUTE_HINT"), 22, UiKit.MUTED))
	var close := UiKit.button(tr("CLOSE"), UiKit.SURFACE_STRONG)
	close.pressed.connect(func() -> void: _chat_panel.visible = false)
	v.add_child(close)


func _build_result_panel() -> void:
	_result_panel = _make_overlay(Vector2(900, 560))
	var v := UiKit.vbox(20)
	_result_panel.get_child(0).add_child(v)
	_result_title = UiKit.label("", 54, UiKit.ACCENT)
	v.add_child(_result_title)
	_result_body = UiKit.label("", 30)
	_result_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_result_body)
	_result_btn = UiKit.button(tr("BACK_TO_ROOM"), UiKit.ACCENT)
	_result_btn.pressed.connect(func() -> void: _go(LOBBY_SCENE))
	v.add_child(_result_btn)


func _make_overlay(min_size: Vector2) -> Panel:
	var p := Panel.new()
	p.visible = false
	p.custom_minimum_size = min_size
	add_child(p)
	p.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	for s in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + s, 32)
	p.add_child(m)
	return p


func _show_result(game_over: bool) -> void:
	var winner := int(_view.get("winner", -1))
	var me := int(_view["you"])
	_result_panel.visible = true
	_result_btn.visible = game_over
	if game_over:
		_result_title.text = tr("YOU_WON_GAME") if winner == me else tr("PLAYER_WON_GAME") % _seat_name(winner)
	else:
		_result_title.text = tr("YOU_WON_ROUND") if winner == me else tr("PLAYER_WON_ROUND") % _seat_name(winner)
	var lines := []
	for i in _view["seats"].size():
		lines.append("%s — %d" % [_seat_name(i), int(_view["seats"][i]["score"])])
	if not game_over:
		lines.append("")
		lines.append(tr("NEXT_ROUND_SOON"))
	_result_body.text = "\n".join(lines)


# ===========================================================================
# Events, chat, misc
# ===========================================================================

func _describe(e: Dictionary, v: Dictionary) -> void:
	var t: String = e["type"]
	var who := _seat_name(int(e.get("player", -1)))
	var line := ""
	match t:
		GameEvent.CARD_PLAYED:
			line = tr("LOG_PLAYED") % [who, _face_text(e["face"])]
		GameEvent.FLIPPED:
			line = tr("LOG_FLIPPED")
		GameEvent.PLAYER_SKIPPED:
			line = tr("LOG_SKIPPED") % who
		GameEvent.DIRECTION_CHANGED:
			line = tr("LOG_REVERSED")
		GameEvent.COLOR_CHOSEN:
			line = tr("LOG_COLOR") % [who, tr(CardDefs.color_key(int(e["color"])))]
		GameEvent.LAST_CARD_CALLED:
			line = tr("LOG_LAST_CARD") % who
		GameEvent.CAUGHT:
			line = tr("LOG_CAUGHT") % [who, _seat_name(int(e["target"]))]
		GameEvent.ROUND_STARTED:
			line = tr("LOG_ROUND") % int(e["round"])
	if line != "":
		_log_lines.append(line)
		if _log_lines.size() > 3:
			_log_lines.pop_front()
		_log_label.text = "\n".join(_log_lines)


func _face_text(f: Dictionary) -> String:
	var k := int(f["k"])
	var col := tr(CardDefs.color_key(int(f["c"])))
	if k == CardDefs.Kind.NUMBER:
		return "%s %d" % [col, int(f["n"])]
	if CardDefs.is_wild_kind(k):
		return tr(CardDefs.kind_key(k))
	return "%s %s" % [tr(CardDefs.kind_key(k)), col]


func _seat_name(seat: int) -> String:
	if _view.is_empty() or seat < 0 or seat >= _view["seats"].size():
		return ""
	return str(_view["seats"][seat]["name"])


func _seat_of_key(key: String) -> int:
	if _view.is_empty():
		return -1
	for i in _view["seats"].size():
		if str(_view["seats"][i].get("key", "")) == key:
			return i
	return -1


func _on_chat(from: String, kind: String, id: int) -> void:
	var seat := _seat_of_key(from)
	var text: String = Protocol.EMOJIS[id] if kind == "emoji" else tr(Protocol.QUICK_CHAT[id])
	AudioManager.play("chat")
	if _seat_widgets.has(seat):
		var l: Label = _seat_widgets[seat]["bubble"]
		l.text = text
		l.modulate.a = 1.0
		var tw := l.create_tween()
		tw.tween_interval(2.5)
		tw.tween_property(l, "modulate:a", 0.0, 0.5)
	elif seat == int(_view.get("you", -2)):
		UiKit.toast(self, text, UiKit.PRIMARY)


func _toggle_mute(seat: int) -> void:
	var key := str(_view["seats"][seat].get("key", ""))
	if key == "":
		return
	var now_muted := not Net.muted.has(key)
	Net.set_muted(key, now_muted)
	UiKit.toast(self, tr("PLAYER_MUTED") if now_muted else tr("PLAYER_UNMUTED"), UiKit.PRIMARY)
	_render(_view)


func _send_type(type: String) -> void:
	for a in _view.get("legal", []):
		if a["type"] == type:
			Net.send_action(a)
			return


func _on_room(room: Dictionary) -> void:
	# Match finished and the host started a rematch from the lobby.
	if bool(room.get("match_finished", false)) and not bool(room.get("in_match", false)):
		_result_btn.visible = true


func _update_conn() -> void:
	match Net.state:
		NetSession.State.ONLINE:
			_conn_label.text = "%d ms" % Net.latency_ms if Net.latency_ms >= 0 else tr("NET_ONLINE")
			_conn_label.add_theme_color_override("font_color", UiKit.GOOD)
		_:
			_conn_label.text = tr("NET_RECONNECTING")
			_conn_label.add_theme_color_override("font_color", UiKit.WARN)


func _confirm_leave() -> void:
	# Leaving hands the seat to the server bot; ask first.
	var dlg := ConfirmationDialog.new()
	dlg.dialog_text = tr("LEAVE_CONFIRM")
	dlg.ok_button_text = tr("LEAVE")
	dlg.cancel_button_text = tr("CANCEL")
	dlg.confirmed.connect(func() -> void: Net.leave_room())
	add_child(dlg)
	dlg.popup_centered()


func _go(scene: String) -> void:
	get_tree().call_deferred("change_scene_to_file", scene)
