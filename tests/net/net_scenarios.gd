extends Node
## Online integration tests over real WebSocket connections.
## Needs a running server; see tests/net/run_net_tests.sh.

var url := "ws://127.0.0.1:8931"
var failures: Array[String] = []
var _scenario := ""
var _client_n := 0
var _clients: Array[NetSession] = []


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--url="):
			url = a.substr(6)
	await _run_all()
	print("\n%d failures" % failures.size())
	for f in failures:
		print("  - " + f)
	get_tree().quit(1 if failures.size() > 0 else 0)


func _run_all() -> void:
	var scenarios := [
		"full_match_2", "full_match_3", "full_match_4",
		"illegal_moves", "reconnect_mid_match", "grace_expiry_bot_takes_over",
		"lobby_rules", "quick_match", "public_rooms", "chat_and_mute", "identity_persists",
		"bots_fill_room",
	]
	for s in scenarios:
		_scenario = s
		var before := failures.size()
		var t0 := Time.get_ticks_msec()
		await call(s)
		await _cleanup()
		var ok := failures.size() == before
		print("  %s  %s (%.1fs)" % ["ok  " if ok else "FAIL", s, (Time.get_ticks_msec() - t0) / 1000.0])


# ===========================================================================
# Helpers
# ===========================================================================

func fail(msg: String) -> void:
	failures.append("%s: %s" % [_scenario, msg])


func check(cond: bool, msg: String) -> void:
	if not cond:
		fail(msg)


func wait_until(cond: Callable, timeout: float = 10.0) -> bool:
	var end := Time.get_ticks_msec() + int(timeout * 1000)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await get_tree().process_frame
	return false


func wait_seconds(s: float) -> void:
	await get_tree().create_timer(s).timeout


class Log:
	var events: Array = []      # event types in arrival order
	var seqs: Array = []
	var errors: Array = []
	var rejected: Array = []
	var chats: Array = []
	var left: Array = []
	var statuses: Array = []
	var game_over := false
	var winner := -1


func make_client(name: String, fresh: bool = true) -> NetSession:
	_client_n += 1
	var c := NetSession.new()
	c.name = "client_%d" % _client_n
	c.identity_path = "user://test_identity_%s.cfg" % name
	if fresh:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(c.identity_path))
	c.display_name = name
	var log := Log.new()
	c.set_meta("log", log)
	c.match_updated.connect(func(events: Array, view: Dictionary, full: bool) -> void:
		if not full:
			log.seqs.append(int(view.get("seq", -1)))
		for e in events:
			log.events.append(e["type"])
			if e["type"] == GameEvent.GAME_OVER:
				log.game_over = true
				log.winner = int(e["winner"])
	)
	c.server_error.connect(func(code: String, req: String) -> void: log.errors.append(code))
	c.action_rejected.connect(func(err: String) -> void: log.rejected.append(err))
	c.chat_received.connect(func(from: String, kind: String, id: int) -> void: log.chats.append([from, kind, id]))
	c.left_room.connect(func(reason: String) -> void: log.left.append(reason))
	c.player_status_changed.connect(func(k: String, connected: bool, bot: bool) -> void: log.statuses.append([k, connected, bot]))
	add_child(c)
	c.connect_to_server(url)
	_clients.append(c)
	if not await wait_until(func() -> bool: return c.is_online(), 10.0):
		fail("%s could not connect" % name)
	return c


func L(c: NetSession) -> Log:
	return c.get_meta("log")


func _cleanup() -> void:
	for c in _clients:
		if c.is_online() and c.in_room():
			c.leave_room()
	await wait_seconds(0.2)
	for c in _clients:
		c.disconnect_from_server()
		c.queue_free()
	_clients.clear()
	await wait_seconds(0.2)


## Creates a private room with `n` players; returns the clients, host first.
func make_room(n: int, max_players: int = -1) -> Array[NetSession]:
	var out: Array[NetSession] = []
	var host := await make_client("host_%s" % _scenario)
	host.create_room("Test %s" % _scenario, max_players if max_players > 0 else n, false)
	await wait_until(func() -> bool: return host.in_room(), 5.0)
	out.append(host)
	var code := str(host.room.get("code", ""))
	check(code.length() == Protocol.ROOM_CODE_LENGTH, "room code issued")
	for i in range(1, n):
		var c := await make_client("p%d_%s" % [i, _scenario])
		c.join_room(code)
		out.append(c)
	await wait_until(func() -> bool:
		for c in out:
			if c.room.get("members", []).size() != n:
				return false
		return true, 5.0)
	for c in out:
		check(c.room.get("members", []).size() == n, "%s sees %d members" % [c.display_name, n])
	return out


func start(clients: Array[NetSession]) -> void:
	clients[0].start_game()
	var ok := await wait_until(func() -> bool:
		for c in clients:
			if not c.in_match():
				return false
		return true, 5.0)
	check(ok, "match started on every client")


## What a player taps: call last card first, otherwise the first offered move.
func pick(c: NetSession) -> Dictionary:
	var legal := c.legal_actions()
	for a in legal:
		if a["type"] == GameAction.CALL_LAST_CARD:
			return a
	for t in [GameAction.CHOOSE_COLOR, GameAction.PLAY, GameAction.DRAW, GameAction.PASS]:
		for a in legal:
			if a["type"] == t:
				return a
	return {}


## Every connected client acts whenever it has a move. Runs until game over.
func play_until_game_over(clients: Array[NetSession], timeout: float = 120.0) -> bool:
	var last_sent := {}
	var end := Time.get_ticks_msec() + int(timeout * 1000)
	while Time.get_ticks_msec() < end:
		var done := true
		for c in clients:
			if not L(c).game_over:
				done = false
		if done:
			return true
		for c in clients:
			if not c.is_online() or not c.in_match():
				continue
			var seq := int(c.view.get("seq", -1))
			if last_sent.get(c, -2) == seq:
				continue # wait for the server's answer before acting again
			var a := pick(c)
			if not a.is_empty():
				last_sent[c] = seq
				c.send_action(a)
		await get_tree().process_frame
	return false


# ===========================================================================
# Scenarios
# ===========================================================================

func full_match_2() -> void:
	await _full_match(2)


func full_match_3() -> void:
	await _full_match(3)


func full_match_4() -> void:
	await _full_match(4)


func _full_match(n: int) -> void:
	var cs := await make_room(n)
	cs[1].start_game()
	await wait_until(func() -> bool: return L(cs[1]).errors.has(Protocol.ERR_NOT_HOST), 3.0)
	check(L(cs[1]).errors.has(Protocol.ERR_NOT_HOST), "only host may start")
	await start(cs)
	# Hands are private: each client sees its own cards, only counts/backs of others.
	for c in cs:
		var me := int(c.view["you"])
		for i in c.view["seats"].size():
			var seat: Dictionary = c.view["seats"][i]
			check(seat.has("hand") == (i == me), "only own hand visible")
	var finished := await play_until_game_over(cs)
	check(finished, "match reached game over")
	var ref := L(cs[0])
	for c in cs:
		check(L(c).events == ref.events, "%s saw the same events in the same order" % c.display_name)
		check(L(c).winner == ref.winner, "same winner")
		check(L(c).rejected.is_empty(), "no legal move rejected: %s" % str(L(c).rejected))
		var s: Array = L(c).seqs
		for i in range(1, s.size()):
			if int(s[i]) != int(s[i - 1]) + 1:
				fail("sequence gap on %s at %d: %s -> %s" % [c.display_name, i, s[i - 1], s[i]])
				break
	check(ref.events.has(GameEvent.FLIPPED) or ref.events.size() > 0, "events flowed")
	print("        %d players: %d events, winner seat %d" % [n, ref.events.size(), ref.winner])
	# Room returns to lobby: host can start a rematch.
	await wait_until(func() -> bool: return bool(cs[0].room.get("match_finished", false)), 3.0)
	check(bool(cs[0].room.get("match_finished", false)), "room back in lobby")


func illegal_moves() -> void:
	var cs := await make_room(3)
	await start(cs)
	var actor := -1
	for i in cs.size():
		if int(cs[i].view["current"]) == int(cs[i].view["you"]) and not cs[i].legal_actions().is_empty():
			actor = i
	# Wild start: the chooser acts first; just resolve it.
	if actor == -1:
		for c in cs:
			var a := pick(c)
			if not a.is_empty():
				c.send_action(a)
		await wait_seconds(0.3)
		for i in cs.size():
			if int(cs[i].view["current"]) == int(cs[i].view["you"]):
				actor = i
	check(actor != -1, "found current player")
	var other := cs[(actor + 1) % cs.size()]
	var cur := cs[actor]
	var seq_before := int(cur.view["seq"])
	var other_card: int = other.view["seats"][int(other.view["you"])]["hand"][0]["id"]
	# 1. out of turn
	other.send_action(GameAction.play(0, other_card, CardDefs.CardColor.RED))
	# 2. spoofed player field pointing at the current player
	other.send_action({"type": GameAction.DRAW, "player": int(cur.view["you"])})
	# 3. card that is not in the sender's hand
	cur.send_action(GameAction.play(0, other_card, CardDefs.CardColor.RED))
	# 4. server-only action
	cur.send_action(GameAction.next_round())
	# 5. garbage
	cur._raw_send({"t": Protocol.ACTION, "action": "drop table"})
	cur._ws.send_text("{not json")
	await wait_seconds(0.6)
	check(L(other).rejected.count(RulesEngine.ERR_NOT_YOUR_TURN) == 2, "out-of-turn and spoofed moves rejected: %s" % str(L(other).rejected))
	check(L(cur).rejected.has(RulesEngine.ERR_CARD_NOT_IN_HAND), "foreign card rejected")
	check(L(cur).rejected.has(Protocol.ERR_BAD_MESSAGE), "server-only action rejected")
	check(L(cur).errors.has(Protocol.ERR_BAD_MESSAGE), "garbage rejected")
	check(int(cur.view["seq"]) == seq_before, "no state change after illegal moves")
	check(other.view["seats"][int(other.view["you"])]["hand"].size() == other.view["seats"][int(other.view["you"])]["hand_count"], "hand intact")


func reconnect_mid_match() -> void:
	var cs := await make_room(3)
	await start(cs)
	var victim := cs[2]
	var hand_before := _hand_ids(victim)
	var victim_key := victim.key
	# Simulate the phone losing its network: drop the socket without a goodbye.
	victim._ws = null
	victim._retry_at = victim.now() + 2.5 # stays offline a moment
	victim._set_state(NetSession.State.RECONNECTING)
	var seen := await wait_until(func() -> bool:
		for st in L(cs[0]).statuses:
			if st[0] == victim_key and st[1] == false:
				return true
		return false, 8.0)
	check(seen, "others see the player as disconnected")
	var back := await wait_until(func() -> bool: return victim.is_online() and victim.in_match(), 10.0)
	check(back, "auto-reconnected into the match")
	check(victim.key == victim_key, "same identity after reconnect")
	var hand_after := _hand_ids(victim)
	# The hand may have changed if the server played a timed-out turn for them.
	check(hand_after.size() > 0, "hand restored")
	var common := 0
	for id in hand_after:
		if hand_before.has(id):
			common += 1
	check(common >= hand_before.size() - 2, "same cards after reconnect")
	var seen_back := await wait_until(func() -> bool:
		for st in L(cs[0]).statuses:
			if st[0] == victim_key and st[1] == true:
				return true
		return false, 5.0)
	check(seen_back, "others see the player back online")
	check(await play_until_game_over(cs), "match continues to the end after reconnect")


func grace_expiry_bot_takes_over() -> void:
	# A phone that drops out during a match keeps its seat: the seat plays
	# itself on time-outs and the player can come back even after the grace
	# period (which only applies in the lobby).
	var cs := await make_room(3)
	await start(cs)
	var gone := cs[2]
	var gone_key := gone.key
	var seat := int(gone.view["you"])
	gone.disconnect_from_server()
	await wait_seconds(12.0) # longer than --grace
	var remaining: Array[NetSession] = [cs[0], cs[1]]
	check(cs[0].in_match(), "match goes on without them")
	check(str(cs[0].view["seats"][seat].get("key", "")) == gone_key, "seat still theirs")
	gone.connect_to_server(url)
	check(await wait_until(func() -> bool: return gone.is_online() and gone.in_match(), 10.0), "back in the match after the grace period")
	check(gone.key == gone_key and int(gone.view.get("you", -1)) == seat, "same account, same seat")
	var all3: Array[NetSession] = [cs[0], cs[1], gone]
	check(await play_until_game_over(all3), "match finishes with everyone")


func lobby_rules() -> void:
	var cs := await make_room(3, 3)
	var code := str(cs[0].room["code"])
	# full
	var extra := await make_client("extra")
	extra.join_room(code)
	await wait_until(func() -> bool: return L(extra).errors.has(Protocol.ERR_ROOM_FULL), 3.0)
	check(L(extra).errors.has(Protocol.ERR_ROOM_FULL), "full room refused")
	# wrong code
	extra.join_room("ZZZZZZ")
	await wait_until(func() -> bool: return L(extra).errors.has(Protocol.ERR_ROOM_NOT_FOUND), 3.0)
	check(L(extra).errors.has(Protocol.ERR_ROOM_NOT_FOUND), "unknown code refused")
	# kick (non-host cannot, host can)
	cs[1].kick(cs[2].key)
	await wait_until(func() -> bool: return L(cs[1]).errors.has(Protocol.ERR_NOT_HOST), 3.0)
	check(L(cs[1]).errors.has(Protocol.ERR_NOT_HOST), "non-host cannot kick")
	cs[0].kick(cs[2].key)
	await wait_until(func() -> bool: return L(cs[2]).left.has("kicked"), 3.0)
	check(L(cs[2]).left.has("kicked"), "kicked player informed")
	await wait_until(func() -> bool: return cs[0].room.get("members", []).size() == 2, 3.0)
	check(cs[0].room["members"].size() == 2, "member list updated")
	# host leaves -> next member becomes host
	var new_host_key := cs[1].key
	cs[0].leave_room()
	await wait_until(func() -> bool: return cs[1].is_host(), 3.0)
	check(cs[1].is_host(), "host role passed on (%s)" % new_host_key)
	# started rooms refuse newcomers
	cs[0].join_room(code)
	await wait_until(func() -> bool: return cs[0].in_room(), 3.0)
	await start([cs[1], cs[0]])
	extra.join_room(code)
	await wait_until(func() -> bool: return L(extra).errors.has(Protocol.ERR_ROOM_STARTED), 3.0)
	check(L(extra).errors.has(Protocol.ERR_ROOM_STARTED), "cannot join a match in progress")


func quick_match() -> void:
	var a := await make_client("qa")
	var b := await make_client("qb")
	var c := await make_client("qc")
	for x in [a, b, c]:
		x.quick_match()
	var grouped := await wait_until(func() -> bool:
		return a.in_room() and b.in_room() and c.in_room() \
			and a.room["code"] == b.room["code"] and b.room["code"] == c.room["code"], 5.0)
	check(grouped, "random players put in one room")
	var started := await wait_until(func() -> bool: return a.in_match() and b.in_match() and c.in_match(), 6.0)
	check(started, "quick match starts after the wait")
	check(a.view["seats"].size() == 3, "3 seats")


func public_rooms() -> void:
	var a := await make_client("pub_host")
	a.create_room("Open Table", 6, true)
	var b := await make_client("priv_host")
	b.create_room("Secret Table", 4, false)
	await wait_until(func() -> bool: return a.in_room() and b.in_room(), 3.0)
	var finder := await make_client("finder")
	var got := []
	finder.room_list_received.connect(func(rooms: Array) -> void: got.assign(rooms))
	finder.list_rooms()
	await wait_until(func() -> bool: return not got.is_empty(), 3.0)
	var codes := got.map(func(r: Dictionary) -> String: return r["code"])
	check(codes.has(a.room["code"]), "public room listed")
	check(not codes.has(b.room["code"]), "private room hidden")
	finder.join_room(str(a.room["code"]))
	await wait_until(func() -> bool: return finder.in_room(), 3.0)
	check(finder.in_room(), "joined from the list")


func chat_and_mute() -> void:
	var cs := await make_room(3)
	cs[0].send_chat("quick", 1)
	await wait_until(func() -> bool: return L(cs[1]).chats.size() == 1, 3.0)
	check(L(cs[1]).chats.size() == 1 and L(cs[1]).chats[0][2] == 1, "quick message delivered")
	cs[0].send_chat("emoji", 3) # too soon
	await wait_until(func() -> bool: return L(cs[0]).errors.has(Protocol.ERR_RATE_LIMIT), 3.0)
	check(L(cs[0]).errors.has(Protocol.ERR_RATE_LIMIT), "chat rate limited")
	cs[1].send_chat("text", 0)
	cs[2].send_chat("quick", 999)
	await wait_until(func() -> bool: return L(cs[2]).errors.has(Protocol.ERR_BAD_CHAT), 3.0)
	check(L(cs[1]).errors.has(Protocol.ERR_BAD_CHAT) and L(cs[2]).errors.has(Protocol.ERR_BAD_CHAT), "free text / unknown ids refused")
	cs[2].set_muted(cs[0].key, true)
	await wait_seconds(1.2)
	var before := L(cs[2]).chats.size()
	cs[0].send_chat("emoji", 2)
	await wait_until(func() -> bool: return L(cs[1]).chats.size() == 2, 3.0)
	await wait_seconds(0.3)
	check(L(cs[1]).chats.size() == 2, "unmuted player receives")
	check(L(cs[2]).chats.size() == before, "muted sender filtered on the server")


func identity_persists() -> void:
	var a := await make_client("persist")
	var k := a.key
	a.disconnect_from_server()
	var again := await make_client("persist", false)
	check(again.key == k, "same account after app restart")
	var forged := await make_client("forger")
	forged.disconnect_from_server()
	forged.key = k
	forged._token = "00" # wrong token
	forged.connect_to_server(url)
	await wait_until(func() -> bool: return forged.is_online(), 5.0)
	check(forged.key != k, "cannot take over an account without its token")


func _hand_ids(c: NetSession) -> Array:
	var out := []
	for card in c.view["seats"][int(c.view["you"])]["hand"]:
		out.append(int(card["id"]))
	return out


func bots_fill_room() -> void:
	var host := await make_client("bot_host")
	host.create_room("With bots", 4, false)
	await wait_until(func() -> bool: return host.in_room(), 5.0)
	host.add_bot(AiPlayer.Level.EXPERT)
	host.add_bot(AiPlayer.Level.EASY)
	host.add_bot(AiPlayer.Level.HARD)
	check(await wait_until(func() -> bool: return host.room.get("members", []).size() == 4, 5.0), "three bots added")
	var bots: Array = host.room["members"].filter(func(m: Dictionary) -> bool: return bool(m.get("bot", false)))
	check(bots.size() == 3, "members marked as bots")
	host.add_bot(1)
	await wait_until(func() -> bool: return L(host).errors.has(Protocol.ERR_ROOM_FULL), 3.0)
	check(L(host).errors.has(Protocol.ERR_ROOM_FULL), "cannot exceed room size")
	host.kick(str(bots[1]["key"]))
	check(await wait_until(func() -> bool: return host.room.get("members", []).size() == 3, 5.0), "bot removed")
	await start([host])
	var me := int(host.view["you"])
	var others: Array = []
	for i in host.view["seats"].size():
		if i != me:
			others.append(bool(host.view["seats"][i]["bot"]))
	check(others == [true, true], "bot seats flagged in the match view")
	check(await play_until_game_over([host]), "match with bots reaches game over")
	check(host.is_host(), "human stays host")
