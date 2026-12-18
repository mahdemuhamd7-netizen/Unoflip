extends Control
## Online game table. Renders only what the server sends (the player's own
## view) and sends intents back. Never decides rules on its own: playable
## cards come from the server's "legal" list.

const LOBBY_SCENE := "res://scenes/multiplayer/lobby.tscn"
const MENU_SCENE := "res://scenes/multiplayer/online_menu.tscn"
const MAIN_MENU := "res://scenes/main_menu/main_menu.tscn"
const C := CardDefs.CardColor

var _bg: BackgroundView
var _opponents: Control # seats placed around the table edge
var _deck: PileView
var _discard: PileView
var _fx: TableFx
var _felt: ColorRect
var _color_ring: Panel
var _side_label: Label
var _dir_label: Label
var _turn_label: Label
var _timer_bar: ProgressBar
var _log_label: Label
var _hand: HandFan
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
var _chat_history: VBoxContainer
var _react_menu: Control
var _seat_widgets := {} # seat -> {avatar, count, backs, bubble, tag, catch}
var _last_side := -1
var _log_lines: Array[String] = []
var _hold_discard := 0
var _xp_gained := -1
var _last_round := -1


func _ready() -> void:
	var m := UiKit.setup_screen(self)
	_bg = get_child(0) as BackgroundView
	# The card table under everything.
	_felt = ColorRect.new()
	_felt.set_anchors_preset(Control.PRESET_FULL_RECT)
	_felt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fm := ShaderMaterial.new()
	fm.shader = preload("res://shaders/table_felt.gdshader")
	_felt.material = fm
	add_child(_felt)
	move_child(_felt, 1)
	_felt.resized.connect(func() -> void: fm.set_shader_parameter("rect_size", _felt.size))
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

	# Room at the top of the table for the seats across from you.
	var top_gap := Control.new()
	top_gap.custom_minimum_size.y = 190
	top_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top_gap)

	# Center: piles + info
	var center := UiKit.hbox(40)
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(center)
	_deck = PileView.new(150, true)
	_deck.pressed.connect(func() -> void: _send_type(GameAction.DRAW))
	center.add_child(_deck)
	var ring_holder := CenterContainer.new()
	_color_ring = Panel.new()
	_color_ring.custom_minimum_size = Vector2(300, 320)
	ring_holder.add_child(_color_ring)
	_discard = PileView.new(170, false)
	_discard.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_discard.set_anchors_preset(Control.PRESET_FULL_RECT)
	_color_ring.add_child(_discard)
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
	_hand = HandFan.new(150, true)
	_hand.depth = 4.0
	_hand.rest_tilt = -8.0
	_hand.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hand.custom_minimum_size.y = 262
	_hand.card_pressed.connect(_on_card_pressed)
	_hand.card_selected.connect(_on_card_selected)
	bottom.add_child(_hand)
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

	# Opponents sit around the table edge: left, across, right.
	_opponents = Control.new()
	_opponents.set_anchors_preset(Control.PRESET_FULL_RECT)
	_opponents.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_opponents.layout_direction = Control.LAYOUT_DIRECTION_LTR
	add_child(_opponents)
	_opponents.resized.connect(_layout_seats)

	_fx = TableFx.new()
	add_child(_fx)
	_build_color_picker()
	_build_chat_panel()
	_build_result_panel()

	Net.match_updated.connect(_on_update)
	Net.action_rejected.connect(func(err: String) -> void:
		AudioManager.play("error")
		UiKit.toast(self, tr(err)))
	Net.chat_received.connect(_on_chat)
	Net.left_room.connect(func(_r: String) -> void: _go(MAIN_MENU if Net.is_local() else MENU_SCENE))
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
	_timer_bar.visible = total < 600.0 # no turn timer in offline games
	_timer_bar.max_value = total
	_timer_bar.value = clampf(left, 0.0, total)


# ===========================================================================
# Rendering
# ===========================================================================

func _on_update(events: Array, view: Dictionary, full: bool) -> void:
	var me := int(view.get("you", -1))
	# Where things are *before* the screen changes: flights start from here.
	var hand_rects := {}
	for cv in _hand.cards():
		hand_rects[cv.card_id] = _hand.global_rect_of(cv.card_id)
	var pile_rects := [_deck.top_global_rect(), _discard.top_global_rect()]
	var seat_rects := {}
	for seat in _seat_widgets:
		seat_rects[seat] = (_seat_widgets[seat]["avatar"] as Control).get_global_rect()
	var side_before := _last_side if _last_side != -1 else int(view.get("side", 0))
	for e in events:
		_describe(e, view)
		AudioManager.play_event(e, me)
	if full:
		_hold_discard = 0
	else:
		for e in events:
			if e["type"] == GameEvent.CARD_PLAYED:
				_hold_discard += 1
	_render(view)
	if full:
		_pending_wild = -1
	else:
		_animate(events, view, me, hand_rects, seat_rects, side_before, pile_rects)


func _render(v: Dictionary) -> void:
	_view = v
	set_meta("view_at", Time.get_ticks_msec())
	var me := int(v["you"])
	var seats: Array = v["seats"]
	var side := int(v["side"])
	if side != _last_side:
		var target := 1.0 if side == CardDefs.Side.DARK else 0.0
		var dur := 0.8 if _last_side != -1 else 0.0
		var tw := create_tween().set_parallel(true)
		tw.tween_property(_bg, "side_blend", target, dur)
		tw.tween_method(func(x: float) -> void: (_felt.material as ShaderMaterial).set_shader_parameter("side_blend", x),
			1.0 - target if _last_side != -1 else target, target, maxf(dur, 0.01))
		AudioManager.play_side_music(side == CardDefs.Side.DARK)
		_last_side = side
	_side_label.text = tr("SIDE_DARK") if side == CardDefs.Side.DARK else tr("SIDE_LIGHT")
	_dir_label.text = tr("DIR_CLOCKWISE") if int(v["direction"]) == 1 else tr("DIR_COUNTER")

	var round_no := int(v.get("round_number", 0))
	var reset_pile := round_no != _last_round
	_last_round = round_no
	if _hold_discard == 0:
		var top: Dictionary = v.get("top_face", {})
		_discard.push_card(top, side, reset_pile or _discard.top_face().is_empty() or side != int(_discard.get_meta("side", side)))
		_discard.set_meta("side", side)
	var active := int(v.get("active_color", C.WILD))
	var ring := UiKit.style(Color(CardDefs.COLOR_VALUES[active], 0.22), 170, 6, Color(CardDefs.COLOR_VALUES[active], 0.9))
	ring.shadow_color = Color(CardDefs.COLOR_VALUES[active], 0.45)
	ring.shadow_size = 40
	_color_ring.add_theme_stylebox_override("panel", ring)

	var legal: Array = v.get("legal", [])
	var playable := {}
	var has := {}
	for a in legal:
		has[a["type"]] = true
		if a["type"] == GameAction.PLAY:
			playable[int(a["card_id"])] = true
	# The draw pile shows its top card's other side, like the real deck.
	_deck.set_deck(v.get("draw_top_back", {}), CardDefs.other_side(side), int(v.get("draw_count", 0)), has.has(GameAction.DRAW))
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
	elif _places(v).has(me):
		_turn_label.text = tr("YOU_FINISHED") % (_places(v).find(me) + 1)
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


## Finishing order as whole numbers (over the network JSON turns them into
## decimals, which would not match seat numbers).
static func _places(v: Dictionary) -> Array:
	var out := []
	for x in v.get("places", []):
		out.append(int(x))
	return out


func _render_opponents(v: Dictionary, me: int) -> void:
	var seats: Array = v["seats"]
	var n := seats.size()
	if _opponents.get_child_count() != n - 1:
		for c in _opponents.get_children():
			_opponents.remove_child(c)
			c.queue_free()
		_seat_widgets.clear()
		# Seats in play order starting after me, clockwise from my left.
		var spots := _seat_spots(n - 1)
		for k in range(1, n):
			var seat := (me + k) % n
			_opponents.add_child(_make_seat(seat, spots[k - 1]))
		_layout_seats()
	var places: Array = _places(v)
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
		var count: Label = w["count"]
		var place := places.find(seat) + 1
		var finished := place > 0 and int(s["hand_count"]) == 0
		if finished:
			count.text = tr("PLACE_N") % place
			count.add_theme_color_override("font_color", PLACE_COLORS[mini(place - 1, 3)])
		else:
			count.text = str(int(s["hand_count"]))
			count.add_theme_color_override("font_color", UiKit.ACCENT)
		av.modulate.a = 0.55 if finished else 1.0
		var tag: Label = w["tag"]
		if bool(s.get("bot", false)):
			var lvl := int(s.get("level", -1))
			tag.text = tr("BOT_LEVEL") % tr(AiPlayer.LEVEL_KEYS[lvl]) if lvl >= 0 else tr("BOT_PLAYING")
			tag.add_theme_color_override("font_color", UiKit.MUTED)
		elif not bool(s.get("connected", true)):
			tag.text = tr("NET_RECONNECTING")
			tag.add_theme_color_override("font_color", UiKit.WARN)
		elif bool(s.get("called_last_card", false)) and int(s["hand_count"]) == 1:
			tag.text = tr("CALL_LAST_CARD")
			tag.add_theme_color_override("font_color", UiKit.BAD)
		else:
			tag.text = ""
		var backs: HandFan = w["backs"]
		var faces: Array = s.get("backs", [])
		var entries := []
		for i in mini(faces.size(), 16):
			entries.append({"face": faces[i]})
		backs.set_cards(entries, CardDefs.other_side(int(v["side"])), false)
		(w["catch"] as Button).visible = can_catch and vulnerable == seat


const PLACE_COLORS := [Color("#ffd34d"), Color("#d9e2f2"), Color("#e39a5b"), Color("#a59fc4")]
const SEAT_SIZE := Vector2(400, 230)
const SEAT_CARD_W := 76.0


## Where each opponent sits, in play order from my left:
## "left", "top_left", "top", "top_right", "right".
func _seat_spots(opponents: int) -> Array:
	match opponents:
		1: return ["top"]
		2: return ["top_left", "top_right"]
		3: return ["left", "top", "right"]
	return ["left", "top_left", "top_right", "right"]


func _layout_seats() -> void:
	var sz := _opponents.size
	if sz.x <= 0.0:
		return
	var pos := {
		"top": Vector2(sz.x / 2.0, 205),
		"top_left": Vector2(sz.x * 0.33, 205),
		"top_right": Vector2(sz.x * 0.67, 205),
		"left": Vector2(250, sz.y * 0.47),
		"right": Vector2(sz.x - 250, sz.y * 0.47),
	}
	for c in _opponents.get_children():
		var spot: String = c.get_meta("spot", "top")
		(c as Control).position = pos[spot] - SEAT_SIZE / 2.0
		for part in c.get_children():
			if part.has_meta("p"):
				(part as Control).position = part.get_meta("p")


## One opponent: avatar with name and card count on the outer side, their
## cards fanned out toward the middle of the table, the visible side up.
func _make_seat(seat: int, spot: String) -> Control:
	var root := Control.new()
	root.layout_direction = Control.LAYOUT_DIRECTION_LTR
	root.set_meta("spot", spot)
	root.size = SEAT_SIZE
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var side_seat := spot == "left" or spot == "right"
	var info := UiKit.vbox(0)
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	info.size = Vector2(130, SEAT_SIZE.y)
	root.add_child(info)
	var av := AvatarView.new(78)
	av.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	info.add_child(av)
	var plate := PanelContainer.new()
	plate.add_theme_stylebox_override("panel", UiKit.style(Color(0.08, 0.06, 0.2, 0.82), 14, 0))
	var name_l := UiKit.label("", 22, UiKit.TEXT)
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_l.custom_minimum_size.x = 124
	plate.add_child(name_l)
	info.add_child(plate)
	var count := UiKit.label("", 30, UiKit.ACCENT)
	info.add_child(count)
	var tag := UiKit.label("", 17, UiKit.MUTED)
	tag.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tag.custom_minimum_size.x = 130
	info.add_child(tag)
	var catch_btn := UiKit.button(tr("CATCH"), UiKit.BAD)
	catch_btn.custom_minimum_size.y = 50
	catch_btn.add_theme_font_size_override("font_size", 22)
	catch_btn.visible = false
	catch_btn.pressed.connect(func() -> void:
		Net.send_action(GameAction.catch_player(0, seat)))
	info.add_child(catch_btn)

	var fan_size := Vector2(SEAT_CARD_W * 3.4, SEAT_CARD_W * 1.5 + 24)
	var backs := HandFan.new(SEAT_CARD_W, false)
	backs.max_spread_deg = 40.0
	# Their cards lie on the table: leaned back in 3D, like the real game.
	backs.depth = 2.6
	backs.rest_tilt = -42.0
	backs.arc_drop = 0.7
	backs.custom_minimum_size = Vector2.ZERO
	backs.size = fan_size
	backs.pivot_offset = fan_size / 2.0
	root.add_child(backs)
	var fan_center: Vector2
	match spot:
		"left":
			# Cards lean in toward the middle of the table.
			info.position = Vector2(0, 0)
			fan_center = Vector2(250, SEAT_SIZE.y / 2.0)
			backs.rotation_degrees = 62.0
		"right":
			info.position = Vector2(SEAT_SIZE.x - 130, 0)
			fan_center = Vector2(SEAT_SIZE.x - 250, SEAT_SIZE.y / 2.0)
			backs.rotation_degrees = -62.0
		_:
			info.position = Vector2(0, -10)
			fan_center = Vector2(160 + fan_size.x / 2.0, SEAT_SIZE.y / 2.0 + 6)
	backs.position = fan_center - fan_size / 2.0
	info.layout_direction = Control.LAYOUT_DIRECTION_LTR
	if side_seat:
		root.move_child(backs, 0) # the avatar stays on top of the cards
	# Chat bubble floats over the avatar instead of taking layout space.
	var bubble := UiKit.label("", 34, UiKit.ACCENT)
	bubble.modulate.a = 0.0
	bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bubble.position = info.position + Vector2(0, -30)
	root.add_child(bubble)
	# Positions are applied again once in the tree (orphans can be mirrored
	# by the Arabic layout).
	for part in [info, backs, bubble]:
		part.set_meta("p", part.position)
	av.pressed.connect(func() -> void: _open_react_menu(seat))
	_seat_widgets[seat] = {"avatar": av, "name": name_l, "count": count, "backs": backs, "tag": tag, "bubble": bubble, "catch": catch_btn}
	return root


func _render_hand(hand: Array, playable: Dictionary) -> void:
	var entries := []
	for h in hand:
		entries.append({"id": int(h["id"]), "face": h["face"], "playable": playable.has(int(h["id"]))})
	_hand.set_cards(entries, int(_view["side"]), not playable.is_empty())


var _tap_hints := 0


func _on_card_selected(_id: int) -> void:
	# Teach the double tap the first few times.
	if _tap_hints < 3:
		_tap_hints += 1
		UiKit.toast(self, tr("TAP_AGAIN"), UiKit.PRIMARY)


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
# Animations
# ===========================================================================

func _seat_card_rect(seat_rect: Rect2) -> Rect2:
	var sz := Vector2(70, 105)
	return Rect2(seat_rect.get_center() - sz / 2.0, sz)


func _animate(events: Array, view: Dictionary, me: int, hand_rects: Dictionary, seat_rects: Dictionary, side_before: int, pile_rects: Array) -> void:
	var deck_rect: Rect2 = pile_rects[0]
	var discard_rect: Rect2 = pile_rects[1]
	var cur_side := side_before
	var delay := 0.0
	var hand_ids := {}
	for h in view["seats"][me].get("hand", []):
		hand_ids[int(h["id"])] = h["face"]
	for e in events:
		match str(e["type"]):
			GameEvent.CARD_PLAYED:
				var p := int(e["player"])
				var face: Dictionary = e["face"]
				var is_flip := int(face.get("k", -1)) == CardDefs.Kind.FLIP
				var from: Rect2 = hand_rects.get(int(e["card_id"]), Rect2()) if p == me else Rect2()
				if from.size == Vector2.ZERO:
					from = _seat_card_rect(seat_rects.get(p, Rect2(size / 2.0, Vector2.ZERO)))
				var dur := 0.42 if p == me else 0.55
				# Opponents' cards spin over in the air as they are revealed.
				_fx.fly(face, cur_side, from, discard_rect, dur, face if p != me else {}, cur_side, randf_range(-0.3, 0.3), delay)
				get_tree().create_timer(delay + dur).timeout.connect(_land_on_discard.bind(face, cur_side, is_flip))
				delay += 0.2
			GameEvent.CARD_DRAWN, GameEvent.CARD_DEALT:
				var p := int(e["player"])
				var back: Dictionary = e.get("back", {})
				var dealt: bool = e["type"] == GameEvent.CARD_DEALT
				var dur := 0.3 if dealt else 0.42
				if p == me and hand_ids.has(int(e["card_id"])):
					var cid := int(e["card_id"])
					var target := _hand.global_rect_of(cid)
					var cv := _hand.card_by_id(cid)
					if cv != null:
						cv.modulate.a = 0.0
						var tw := cv.create_tween()
						tw.tween_interval(delay + dur)
						tw.tween_property(cv, "modulate:a", 1.0, 0.05)
					# Your card leaves the deck showing its other side, then turns over.
					_fx.fly(back, CardDefs.other_side(cur_side), deck_rect, target, dur, hand_ids[cid], cur_side, 0.0, delay)
				else:
					var to := _seat_card_rect(seat_rects.get(p, Rect2(Vector2(size.x / 2.0, 0), Vector2.ZERO)))
					_fx.fly(back, CardDefs.other_side(cur_side), deck_rect, to, dur, {}, -1, 0.0, delay)
				delay += 0.035 if dealt else 0.09
			GameEvent.FLIPPED:
				cur_side = int(e["side"])
				get_tree().create_timer(delay + 0.4).timeout.connect(_flip_moment.bind(cur_side == CardDefs.Side.DARK))
				delay += 0.7
			GameEvent.TURN_CHANGED:
				if int(e["player"]) == me:
					get_tree().create_timer(delay + 0.1).timeout.connect(_hand.wave)
			GameEvent.GAME_OVER:
				var scores: Array = e.get("scores", [])
				var mine := int(scores[me]) if me < scores.size() else 0
				_xp_gained = Profile.record_match(int(e["winner"]) == me, mine,
					"offline" if Net.is_local() else "online", view["seats"].size())
				if int(e["winner"]) == me:
					get_tree().create_timer(delay + 0.3).timeout.connect(_fx.confetti)
			GameEvent.PLAYER_FINISHED:
				if int(e["player"]) == me and int(e["place"]) <= 3:
					get_tree().create_timer(delay + 0.3).timeout.connect(_fx.confetti)
			GameEvent.ROUND_OVER:
				if int(e["winner"]) == me and not e.has("places"):
					get_tree().create_timer(delay + 0.3).timeout.connect(_fx.confetti)


func _land_on_discard(face: Dictionary, side: int, was_flip: bool) -> void:
	_hold_discard = maxi(0, _hold_discard - 1)
	if was_flip and not _view.is_empty():
		# The pile was turned over: the old bottom card is now on top.
		_discard.push_card(_view.get("top_face", {}), int(_view["side"]), true)
	else:
		_discard.push_card(face, side)
	if _hold_discard == 0 and not _view.is_empty():
		_discard.push_card(_view.get("top_face", {}), int(_view["side"]))
	var top := _discard.top_card()
	top.scale = Vector2(1.12, 1.12)
	top.create_tween().tween_property(top, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## FLIP: flash + shock ring, then every card on the table turns over in 3D.
func _flip_moment(to_dark: bool) -> void:
	_fx.flip_burst(_discard.top_global_rect().get_center(), to_dark)
	var cards := _hand.cards()
	for i in cards.size():
		var cv := cards[i]
		cv.tilt_y = 90.0
		var tw := cv.create_tween()
		tw.tween_interval(0.05 + i * 0.05)
		tw.tween_property(cv, "tilt_y", 0.0, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	for pile in [_discard.top_card(), _deck.top_card()]:
		var c: CardView = pile
		c.tilt_y = -90.0
		c.create_tween().tween_property(c, "tilt_y", 0.0, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	for seat in _seat_widgets:
		var fan: HandFan = _seat_widgets[seat]["backs"]
		for i in fan.cards().size():
			var c := fan.cards()[i]
			c.tilt_y = 90.0
			var tw := c.create_tween()
			tw.tween_interval(i * 0.03)
			tw.tween_property(c, "tilt_y", 0.0, 0.3)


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
	_chat_panel = _make_overlay(Vector2(1240, 700))
	var v := UiKit.vbox(14)
	_chat_panel.get_child(0).add_child(v)
	var head := UiKit.hbox()
	head.add_child(UiKit.label("💬 " + tr("CHAT"), 40, UiKit.ACCENT, HORIZONTAL_ALIGNMENT_LEFT))
	head.add_child(UiKit.spacer())
	var close := UiKit.button("✕", UiKit.SURFACE_STRONG, 80)
	close.pressed.connect(func() -> void: _chat_panel.visible = false)
	head.add_child(close)
	v.add_child(head)
	# Big colour emoji, two rows.
	var emojis := GridContainer.new()
	emojis.columns = 6
	emojis.add_theme_constant_override("h_separation", 18)
	emojis.add_theme_constant_override("v_separation", 10)
	var ec := CenterContainer.new()
	ec.add_child(emojis)
	v.add_child(ec)
	for i in Protocol.EMOJIS.size():
		var b := UiKit.emoji_button(i, 100)
		var id := i
		b.pressed.connect(func() -> void:
			Net.send_chat("emoji", id)
			_chat_panel.visible = false)
		emojis.add_child(b)
	# Quick phrases.
	var quick := GridContainer.new()
	quick.columns = 4
	quick.add_theme_constant_override("h_separation", 12)
	quick.add_theme_constant_override("v_separation", 12)
	for i in Protocol.QUICK_CHAT.size():
		var b := UiKit.button(tr(Protocol.QUICK_CHAT[i]), UiKit.SURFACE_STRONG)
		b.add_theme_font_size_override("font_size", 26)
		b.custom_minimum_size.y = 64
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var id := i
		b.pressed.connect(func() -> void:
			Net.send_chat("quick", id)
			_chat_panel.visible = false)
		quick.add_child(b)
	v.add_child(quick)
	# Recent messages.
	v.add_child(UiKit.label(tr("CHAT_RECENT"), 22, UiKit.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	_chat_history = UiKit.vbox(4)
	_chat_history.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_chat_history)
	v.add_child(UiKit.label(tr("MUTE_HINT"), 20, UiKit.MUTED))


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
	_result_btn.pressed.connect(func() -> void:
		if Net.is_local():
			Net.leave_room()
			_go(MAIN_MENU)
		else:
			_go(LOBBY_SCENE))
	v.add_child(_result_btn)


func _make_overlay(min_size: Vector2) -> Panel:
	var p := Panel.new()
	p.visible = false
	p.custom_minimum_size = min_size
	add_child(p)
	p.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	p.layout_direction = Control.LAYOUT_DIRECTION_LTR
	p.visibility_changed.connect(func() -> void:
		if p.visible:
			p.reset_size()
			p.size = p.get_combined_minimum_size().max(min_size)
			p.set_anchors_preset(Control.PRESET_TOP_LEFT)
			p.position = (size - p.size) / 2.0)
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
	_result_btn.text = tr("BACK_TO_MENU") if Net.is_local() else tr("BACK_TO_ROOM")
	if game_over:
		_result_title.text = tr("YOU_WON_GAME") if winner == me else tr("PLAYER_WON_GAME") % _seat_name(winner)
	else:
		_result_title.text = tr("YOU_WON_ROUND") if winner == me else tr("PLAYER_WON_ROUND") % _seat_name(winner)
	var lines := []
	var places: Array = _places(_view)
	if game_over and places.size() == _view["seats"].size():
		# Standings: 1st, 2nd, 3rd ...
		for k in places.size():
			lines.append("%s   %s" % [tr("PLACE_N") % (k + 1), _seat_name(int(places[k]))])
	else:
		for i in _view["seats"].size():
			lines.append("%s — %d" % [_seat_name(i), int(_view["seats"][i]["score"])])
	if not game_over:
		lines.append("")
		lines.append(tr("NEXT_ROUND_SOON"))
	elif _xp_gained >= 0:
		lines.append("")
		lines.append(tr("XP_GAINED") % [_xp_gained, Profile.level()])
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
			_log_lines.clear() # a new round or rematch starts with a clean log
			line = tr("LOG_ROUND") % int(e["round"])
		GameEvent.PLAYER_FINISHED:
			line = tr("LOG_FINISHED") % [who, int(e["place"])]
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
	var me := int(_view.get("you", -2))
	AudioManager.play("chat")
	var anchor: Rect2
	if _seat_widgets.has(seat):
		anchor = (_seat_widgets[seat]["avatar"] as Control).get_global_rect()
	elif seat == me:
		# My own messages pop up just above my cards.
		anchor = Rect2(Vector2(size.x / 2.0 - 40, size.y - 330), Vector2(80, 80))
	else:
		return
	var who := tr("CHAT_YOU") if seat == me else _seat_name(seat)
	if kind == "throw":
		var emoji := id / Protocol.THROW_SEATS
		var target := id % Protocol.THROW_SEATS
		var target_rect := _seat_anchor(target)
		if target_rect.size == Vector2.ZERO:
			return
		var target_node: Control = _seat_widgets[target]["avatar"] if _seat_widgets.has(target) else null
		EmojiFx.throw(self, emoji, anchor.get_center(), target_rect.get_center(), target_node)
		_add_history(who + " ➜ " + (tr("CHAT_YOU") if target == me else _seat_name(target)), null, emoji)
		return
	if kind == "emoji":
		UiKit.pop_emoji(self, id, anchor)
		_add_history(who, null, id)
	else:
		_pop_bubble(tr(Protocol.QUICK_CHAT[id]), anchor)
		_add_history(who, tr(Protocol.QUICK_CHAT[id]), -1)


## Speech bubble next to the player's avatar.
func _pop_bubble(text: String, anchor: Rect2) -> void:
	var p := PanelContainer.new()
	var st := UiKit.style(Color("#fffaf0"), 26, 4, Color("#7a3cff"))
	st.set_content_margin_all(16)
	st.content_margin_left = 26
	st.content_margin_right = 26
	st.shadow_color = Color(0, 0, 0, 0.35)
	st.shadow_size = 12
	p.add_theme_stylebox_override("panel", st)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := UiKit.label(text, 30, Color("#22184a"))
	p.add_child(l)
	add_child(p)
	p.reset_size()
	var sz := p.get_combined_minimum_size()
	var pos := Vector2(anchor.get_center().x - sz.x / 2.0, anchor.position.y - sz.y - 6)
	pos.x = clampf(pos.x, 20, size.x - sz.x - 20)
	pos.y = maxf(pos.y, 20)
	p.position = pos
	p.pivot_offset = Vector2(sz.x / 2.0, sz.y)
	p.scale = Vector2(0.2, 0.2)
	var tw := p.create_tween()
	tw.tween_property(p, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(2.6)
	tw.tween_property(p, "modulate:a", 0.0, 0.4)
	tw.tween_callback(p.queue_free)


func _add_history(who: String, text: Variant, emoji: int) -> void:
	var row := UiKit.hbox(10)
	row.add_child(UiKit.label(who + ":", 24, UiKit.ACCENT, HORIZONTAL_ALIGNMENT_LEFT))
	if emoji >= 0:
		var t := TextureRect.new()
		t.texture = UiKit.emoji_texture(emoji)
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		t.custom_minimum_size = Vector2(40, 40)
		row.add_child(t)
	else:
		row.add_child(UiKit.label(str(text), 24, UiKit.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
	_chat_history.add_child(row)
	while _chat_history.get_child_count() > 4:
		var old := _chat_history.get_child(0)
		_chat_history.remove_child(old)
		old.queue_free()


func _seat_anchor(seat: int) -> Rect2:
	if _seat_widgets.has(seat):
		return (_seat_widgets[seat]["avatar"] as Control).get_global_rect()
	if seat == int(_view.get("you", -2)):
		return Rect2(Vector2(size.x / 2.0 - 40, size.y - 330), Vector2(80, 80))
	return Rect2()


## Tapping a player's picture: throw an emoji at them, or mute them.
func _open_react_menu(seat: int) -> void:
	if _react_menu != null and is_instance_valid(_react_menu):
		_react_menu.queue_free()
	var p := PanelContainer.new()
	var st := UiKit.style(Color(0.08, 0.06, 0.2, 0.95), 28, 3, UiKit.PRIMARY)
	st.set_content_margin_all(12)
	p.add_theme_stylebox_override("panel", st)
	p.layout_direction = Control.LAYOUT_DIRECTION_LTR
	var v := UiKit.vbox(8)
	p.add_child(v)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	v.add_child(grid)
	for e in [EmojiFx.HEART, EmojiFx.LAUGH, EmojiFx.ANGRY, EmojiFx.FIRE, EmojiFx.THUMBS, EmojiFx.CRY, EmojiFx.PARTY, EmojiFx.TONGUE]:
		var b := UiKit.emoji_button(e, 76)
		var em: int = e
		b.pressed.connect(func() -> void:
			Net.send_chat("throw", em * Protocol.THROW_SEATS + seat)
			p.queue_free())
		grid.add_child(b)
	var muted := Net.muted.has(str(_view["seats"][seat].get("key", "")))
	var mute := UiKit.button(tr("PLAYER_UNMUTE") if muted else tr("PLAYER_MUTE"), UiKit.SURFACE_STRONG)
	mute.custom_minimum_size.y = 56
	mute.add_theme_font_size_override("font_size", 22)
	mute.pressed.connect(func() -> void:
		_toggle_mute(seat)
		p.queue_free())
	v.add_child(mute)
	add_child(p)
	_react_menu = p
	p.reset_size()
	var a := _seat_anchor(seat)
	var sz := p.get_combined_minimum_size()
	var pos := Vector2(a.get_center().x - sz.x / 2.0, a.end.y + 10)
	pos.x = clampf(pos.x, 20, size.x - sz.x - 20)
	pos.y = clampf(pos.y, 20, size.y - sz.y - 20)
	p.position = pos
	p.pivot_offset = Vector2(sz.x / 2.0, 0)
	p.scale = Vector2(0.3, 0.3)
	p.create_tween().tween_property(p, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	# Closes by itself if not used.
	get_tree().create_timer(5.0).timeout.connect(func() -> void:
		if is_instance_valid(p):
			p.queue_free())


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
	if Net.is_local():
		_conn_label.text = tr("OFFLINE_GAME")
		_conn_label.add_theme_color_override("font_color", UiKit.MUTED)
		return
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
