class_name ServerRoom
extends RefCounted
## A room on the dedicated server: lobby (members, host, kick) and, once
## started, the authoritative match. Every move from a client is validated by
## the RulesEngine here; clients only ever receive their own redacted view.

const P := GameState.Phase

var server: Node # GameServer
var code: String = ""
var room_name: String = ""
var is_public: bool = false
var is_quick: bool = false
var max_players: int = 4
var host_key: String = ""
var members: Array[String] = [] # session keys, lobby order

var engine: RulesEngine
var seat_keys: Array[String] = []  # key per seat ("" for none)
var seat_names: Array[String] = []
var seat_avatars: Array[int] = []
var bot_seats := {}                # seat -> AI level (added bots, and players who left for good)
var _catch_at: float = -1.0
var _catch_by: int = -1
var in_match: bool = false
var match_finished: bool = false
var seq: int = 0

var created_at: float = 0.0
var quick_deadline: float = -1.0
var turn_deadline: float = -1.0
var bot_act_at: float = -1.0
var round_resume_at: float = -1.0
var empty_since: float = -1.0


func _init(p_server: Node, p_code: String) -> void:
	server = p_server
	code = p_code
	created_at = server.now()


func cfg() -> ServerConfig:
	return server.config


# ===========================================================================
# Lobby
# ===========================================================================

func is_full() -> bool:
	return members.size() >= max_players


func has_member(key: String) -> bool:
	return members.has(key)


func add_member(s: ServerSession) -> String:
	if members.has(s.key):
		return ""
	if in_match:
		return Protocol.ERR_ROOM_STARTED
	if is_full():
		return Protocol.ERR_ROOM_FULL
	members.append(s.key)
	s.room_code = code
	if host_key == "":
		host_key = s.key
	empty_since = -1.0
	broadcast_room_state()
	return ""


## reason: "left" | "kicked" | "timeout"
func remove_member(key: String, reason: String) -> void:
	if not members.has(key):
		return
	members.erase(key)
	var s: ServerSession = server.sessions.get(key)
	if s != null and s.is_bot():
		server.sessions.erase(key)
	elif s != null and s.room_code == code:
		s.room_code = ""
		server.send_to(s, {"t": Protocol.LEFT_ROOM, "reason": reason, "code": code})
	if in_match:
		var seat := seat_keys.find(key)
		if seat != -1:
			_replace_with_bot(seat)
	if host_key == key:
		_pick_new_host()
	if not in_match and not has_humans():
		server.close_room(code)
		return
	broadcast_room_state()


func _pick_new_host() -> void:
	host_key = ""
	for k in members:
		var s: ServerSession = server.sessions.get(k)
		if s != null and s.conn != null:
			host_key = k
			return
	for k in members:
		var s: ServerSession = server.sessions.get(k)
		if s != null and not s.is_bot():
			host_key = k
			return


const BOT_NAMES := ["صقر", "نمر", "ذيب", "فهد", "شاهين", "نسر", "سبع", "باز", "ليث"]


func add_bot(by: ServerSession, level: int) -> String:
	if by.key != host_key:
		return Protocol.ERR_NOT_HOST
	if in_match:
		return Protocol.ERR_ROOM_STARTED
	if is_full():
		return Protocol.ERR_ROOM_FULL
	if is_quick:
		return Protocol.ERR_BAD_MESSAGE
	var b := ServerSession.new()
	b.key = "bot-%d" % server.rng.randi()
	var used := []
	for k in members:
		var m: ServerSession = server.sessions.get(k)
		if m != null:
			used.append(m.name)
	var free := BOT_NAMES.filter(func(n: String) -> bool: return not used.has(n))
	b.name = free[server.rng.randi_range(0, free.size() - 1)] if not free.is_empty() else "بوت"
	b.avatar = server.rng.randi_range(0, Protocol.AVATAR_COUNT - 1)
	b.bot_level = clampi(level, 0, 3)
	b.room_code = code
	server.sessions[b.key] = b
	members.append(b.key)
	broadcast_room_state()
	return ""


func kick(by: ServerSession, target_key: String) -> String:
	if by.key != host_key:
		return Protocol.ERR_NOT_HOST
	if in_match:
		return Protocol.ERR_ROOM_STARTED
	if target_key == by.key or not members.has(target_key):
		return Protocol.ERR_BAD_MESSAGE
	remove_member(target_key, "kicked")
	return ""


func public_info() -> Dictionary:
	return {
		"code": code, "name": room_name, "players": members.size(),
		"max_players": max_players, "public": is_public, "quick": is_quick,
	}


func room_state() -> Dictionary:
	var players := []
	for k in members:
		var s: ServerSession = server.sessions.get(k)
		if s == null:
			continue
		var info := s.public_info()
		info["host"] = k == host_key
		players.append(info)
	var d := public_info()
	d["host"] = host_key
	d["members"] = players
	d["in_match"] = in_match
	d["match_finished"] = match_finished
	d["quick_starts_in"] = maxf(0.0, quick_deadline - server.now()) if is_quick and quick_deadline > 0 and not in_match else -1.0
	return d


func broadcast_room_state() -> void:
	var msg := {"t": Protocol.ROOM_STATE, "room": room_state()}
	for k in members:
		var s: ServerSession = server.sessions.get(k)
		if s != null:
			server.send_to(s, msg)


# ===========================================================================
# Match
# ===========================================================================

func start_match(by: ServerSession) -> String:
	if by != null and by.key != host_key:
		return Protocol.ERR_NOT_HOST
	if in_match:
		return Protocol.ERR_ROOM_STARTED
	var connected: Array[String] = []
	for k in members:
		var s: ServerSession = server.sessions.get(k)
		if s != null and s.is_connected_now():
			connected.append(k)
	if connected.size() < 2:
		return Protocol.ERR_NOT_ENOUGH_PLAYERS
	# Members still in their grace period are left out of a new match.
	for k in members.duplicate():
		if not connected.has(k):
			remove_member(k, "timeout")
	seat_keys = connected.duplicate()
	seat_names.clear()
	seat_avatars.clear()
	for k in seat_keys:
		var s: ServerSession = server.sessions[k]
		seat_names.append(s.name)
		seat_avatars.append(s.avatar)
	bot_seats.clear()
	for i in seat_keys.size():
		var bs: ServerSession = server.sessions[seat_keys[i]]
		if bs.is_bot():
			bot_seats[i] = bs.bot_level
	engine = RulesEngine.new()
	var rules := RuleSet.new()
	rules.target_score = cfg().target_score
	var events := engine.new_match(seat_names, server.rng.randi(), rules)
	for i in seat_keys.size():
		engine.state.players[i].player_id = seat_keys[i]
		engine.state.players[i].is_ai = bot_seats.has(i)
	in_match = true
	match_finished = false
	seq = 0
	round_resume_at = -1.0
	_reset_turn_timer()
	broadcast_room_state()
	_broadcast_events(events)
	return ""


func handle_action(s: ServerSession, action: Variant) -> String:
	if not in_match or engine == null:
		return Protocol.ERR_NO_MATCH
	var seat := seat_keys.find(s.key)
	if seat == -1 or bot_seats.has(seat):
		return Protocol.ERR_NO_MATCH
	if typeof(action) != TYPE_DICTIONARY:
		return Protocol.ERR_BAD_MESSAGE
	# Never trust identity fields from the client: rebuild the action from
	# whitelisted fields and force the sender's own seat.
	var a := _sanitize_action(action, seat)
	if a.is_empty():
		return Protocol.ERR_BAD_MESSAGE
	var r := engine.apply(a)
	if not r.ok:
		return r.error
	_after_apply(r.events)
	return ""


func _sanitize_action(raw: Dictionary, seat: int) -> Dictionary:
	var t := str(raw.get("type", ""))
	match t:
		GameAction.PLAY:
			return GameAction.play(seat, int(raw.get("card_id", -1)), int(raw.get("color", CardDefs.CardColor.WILD)))
		GameAction.DRAW:
			return GameAction.draw(seat)
		GameAction.PASS:
			return GameAction.pass_turn(seat)
		GameAction.CHOOSE_COLOR:
			return GameAction.choose_color(seat, int(raw.get("color", CardDefs.CardColor.WILD)))
		GameAction.CALL_LAST_CARD:
			return GameAction.call_last_card(seat)
		GameAction.CATCH:
			return GameAction.catch_player(seat, int(raw.get("target", -1)))
	return {} # next_round is server-driven only


func _after_apply(events: Array) -> void:
	_broadcast_events(events)
	for e in events:
		if e["type"] == GameEvent.GAME_OVER:
			_finish_match()
			return
	_reset_turn_timer()


func _finish_match() -> void:
	in_match = false
	match_finished = true
	turn_deadline = -1.0
	bot_act_at = -1.0
	# Seats that left are gone; members are the humans still here.
	broadcast_room_state()


func _reset_turn_timer() -> void:
	turn_deadline = server.now() + cfg().turn_seconds
	bot_act_at = -1.0


func acting_seat() -> int:
	if engine == null:
		return -1
	var st := engine.state
	if st.phase == P.AWAITING_COLOR:
		return st.color_chooser
	if st.phase == P.AWAITING_PLAY or st.phase == P.AWAITING_DRAWN_DECISION:
		return st.current
	return -1


func _replace_with_bot(seat: int) -> void:
	if bot_seats.has(seat):
		return
	bot_seats[seat] = AiPlayer.Level.NORMAL
	engine.state.players[seat].is_ai = true
	engine.state.players[seat].connected = false
	_broadcast_status(seat_keys[seat], false, true)
	if _human_seat_count() == 0:
		server.close_room(code)
		return
	_send_full_to_all()


func _human_seat_count() -> int:
	var n := 0
	for i in seat_keys.size():
		if not bot_seats.has(i):
			n += 1
	return n


func has_humans() -> bool:
	for k in members:
		var s: ServerSession = server.sessions.get(k)
		if s != null and not s.is_bot():
			return true
	return false


# ===========================================================================
# Sending
# ===========================================================================

func view_for(seat: int) -> Dictionary:
	var v := engine.state.make_view(seat)
	v["you"] = seat
	v["room"] = code
	v["seq"] = seq
	var legal := []
	for a in engine.legal_actions(seat):
		var c := a.duplicate()
		c.erase("player")
		legal.append(c)
	v["legal"] = legal
	v["turn_time_left"] = maxf(0.0, turn_deadline - server.now()) if in_match else 0.0
	v["turn_seconds"] = cfg().turn_seconds
	v["in_match"] = in_match
	for i in v["seats"].size():
		var seat_info: Dictionary = v["seats"][i]
		var key := seat_keys[i]
		var s: ServerSession = server.sessions.get(key)
		seat_info["key"] = key
		seat_info["avatar"] = seat_avatars[i]
		seat_info["bot"] = bot_seats.has(i)
		seat_info["level"] = int(bot_seats.get(i, -1))
		seat_info["connected"] = (not bot_seats.has(i)) and s != null and s.is_connected_now()
	return v


func _broadcast_events(events: Array) -> void:
	seq += 1
	for seat in seat_keys.size():
		if bot_seats.has(seat):
			continue
		var s: ServerSession = server.sessions.get(seat_keys[seat])
		if s == null or not s.is_connected_now():
			continue
		var redacted := []
		for e in events:
			redacted.append(GameEvent.redact_for(e, seat))
		server.send_to(s, {"t": Protocol.MATCH_UPDATE, "seq": seq, "events": redacted, "view": view_for(seat), "full": false})


func send_full(s: ServerSession) -> void:
	var seat := seat_keys.find(s.key)
	if engine == null or seat == -1 or bot_seats.has(seat):
		return
	server.send_to(s, {"t": Protocol.MATCH_UPDATE, "seq": seq, "events": [], "view": view_for(seat), "full": true})


func _send_full_to_all() -> void:
	for seat in seat_keys.size():
		var s: ServerSession = server.sessions.get(seat_keys[seat])
		if s != null and s.is_connected_now():
			send_full(s)


func _broadcast_status(key: String, connected: bool, bot: bool) -> void:
	var msg := {"t": Protocol.PLAYER_STATUS, "key": key, "connected": connected, "bot": bot}
	for k in _audience():
		var s: ServerSession = server.sessions.get(k)
		if s != null and k != key:
			server.send_to(s, msg)


## Everyone who should receive room traffic: lobby members plus human seats.
func _audience() -> Array[String]:
	var out: Array[String] = members.duplicate()
	for i in seat_keys.size():
		if in_match and not bot_seats.has(i) and not out.has(seat_keys[i]):
			out.append(seat_keys[i])
	return out


func chat(s: ServerSession, kind: String, id: int) -> String:
	if not Protocol.valid_chat(kind, id):
		return Protocol.ERR_BAD_CHAT
	var t: float = server.now()
	if t - s.last_chat_at < cfg().chat_cooldown:
		return Protocol.ERR_RATE_LIMIT
	s.last_chat_at = t
	var msg := {"t": Protocol.CHAT_MSG, "from": s.key, "kind": kind, "id": id}
	for k in _audience():
		var r: ServerSession = server.sessions.get(k)
		if r == null or r.muted.has(s.key):
			continue
		server.send_to(r, msg)
	return ""


# ===========================================================================
# Connection events
# ===========================================================================

func on_disconnect(s: ServerSession) -> void:
	var seat := seat_keys.find(s.key) if in_match else -1
	if seat != -1:
		engine.state.players[seat].connected = false
	_broadcast_status(s.key, false, false)
	if host_key == s.key and not in_match:
		_pick_new_host()
	broadcast_room_state()


func on_reconnect(s: ServerSession) -> void:
	var seat := seat_keys.find(s.key) if in_match else -1
	if seat != -1:
		engine.state.players[seat].connected = true
	_broadcast_status(s.key, true, false)
	if host_key == "" or not members.has(host_key):
		_pick_new_host()
	broadcast_room_state()
	if engine != null and (in_match or match_finished):
		send_full(s)


# ===========================================================================
# Timers (called by the server every frame)
# ===========================================================================

func tick(t: float) -> void:
	_check_disconnected(t)
	if server.rooms.get(code) != self:
		return # closed during the check
	if not in_match:
		if is_quick and members.size() >= 2 and (is_full() or t >= quick_deadline):
			start_match(null)
		return
	var st := engine.state
	if st.phase == P.ROUND_OVER:
		if round_resume_at < 0.0:
			round_resume_at = t + cfg().round_pause_seconds
		elif t >= round_resume_at:
			round_resume_at = -1.0
			var r := engine.apply(GameAction.next_round())
			if r.ok:
				_after_apply(r.events)
		return
	_bots_try_catch(t)
	var seat := acting_seat()
	if seat == -1:
		return
	if bot_seats.has(seat):
		if bot_act_at < 0.0:
			bot_act_at = t + cfg().bot_delay_seconds
		elif t >= bot_act_at:
			_auto_act(seat)
	elif t >= turn_deadline:
		_auto_act(seat)


func _auto_act(seat: int) -> void:
	var a: Dictionary = {}
	if bot_seats.has(seat):
		a = AiPlayer.choose(engine, seat, int(bot_seats[seat]), server.rng)
	if a.is_empty():
		a = AutoPlayer.choose(engine, seat)
	if a.is_empty():
		_reset_turn_timer()
		return
	var r := engine.apply(a)
	if r.ok:
		_after_apply(r.events)
	else:
		push_error("[room %s] auto action rejected: %s" % [code, r.error])
		_reset_turn_timer()


## Bots notice players who forgot to call "last card" (after a human-like delay).
func _bots_try_catch(t: float) -> void:
	var v := engine.state.vulnerable_player
	if v == GameState.NO_PLAYER:
		_catch_at = -1.0
		return
	if _catch_at < 0.0:
		for b in bot_seats:
			if b != v and server.rng.randf() < AiPlayer.catch_chance(int(bot_seats[b])):
				_catch_by = b
				_catch_at = t + server.rng.randf_range(0.8, 2.2)
				return
		_catch_at = t + 999.0 # nobody noticed this time
	elif t >= _catch_at and _catch_by >= 0 and engine.can_catch(_catch_by, v):
		var r := engine.apply(GameAction.catch_player(_catch_by, v))
		_catch_at = -1.0
		_catch_by = -1
		if r.ok:
			_after_apply(r.events)


func _check_disconnected(t: float) -> void:
	for k in members.duplicate():
		var s: ServerSession = server.sessions.get(k)
		if s == null:
			members.erase(k)
			continue
		# During a match a dropped player keeps the seat (it plays itself on
		# time-outs) so they can come back; only a very long absence frees it.
		var limit: float = cfg().grace_seconds * (10.0 if in_match else 1.0)
		if not s.is_connected_now() and s.disconnected_at > 0.0 and t - s.disconnected_at > limit:
			remove_member(k, "timeout")
			if server.rooms.get(code) != self:
				return
	var anyone := false
	for k in _audience():
		var s: ServerSession = server.sessions.get(k)
		if s != null and s.conn != null:
			anyone = true
			break
	if anyone:
		empty_since = -1.0
	elif empty_since < 0.0:
		empty_since = t
	elif t - empty_since > cfg().empty_room_ttl:
		server.close_room(code)
