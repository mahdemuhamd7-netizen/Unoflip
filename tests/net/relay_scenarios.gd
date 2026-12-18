extends Node
## Online tests for relay mode (no dedicated server): the room creator's phone
## hosts the match and the others connect through an MQTT broker.
## Run via tests/net/run_relay_tests.sh (local broker) or with
## --broker=wss://broker.hivemq.com:8884/mqtt against the real public one.

var failures: Array[String] = []
var _scenario := ""
var _n := 0
var _clients: Array[NetSession] = []
var _sniffed: Array[String] = []
var _sniffer: MqttLink
var _verbose := false


func _ready() -> void:
	MqttLink.url_override = "ws://127.0.0.1:18830/mqtt"
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--broker="):
			MqttLink.url_override = a.substr(9)
		if a == "--verbose-relay":
			_verbose = true
		if a.begins_with("--only="):
			only = a.substr(7)
	await get_tree().process_frame
	var scenarios := ["full_match_3", "illegal_and_private", "client_reconnects", "host_leaves",
		"public_listing", "quick_match_meets", "chat_and_kick", "offline_vs_ai", "phone_paused"]
	if only != "":
		scenarios = only.split(",")
	for s in scenarios:
		_scenario = s
		var before := failures.size()
		var t0 := Time.get_ticks_msec()
		await call(s)
		await _cleanup()
		print("  %s  %s (%.1fs)" % ["ok  " if failures.size() == before else "FAIL", s, (Time.get_ticks_msec() - t0) / 1000.0])
	print("\n%d failures" % failures.size())
	for f in failures:
		print("  - " + f)
	get_tree().quit(1 if failures.size() > 0 else 0)


func fail(m: String) -> void:
	failures.append("%s: %s" % [_scenario, m])


func check(c: bool, m: String) -> void:
	if not c:
		fail(m)


func wait_until(cond: Callable, timeout: float = 10.0) -> bool:
	var end := Time.get_ticks_msec() + int(timeout * 1000)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await get_tree().process_frame
	return false


func wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


class Log:
	var events: Array = []
	var errors: Array = []
	var rejected: Array = []
	var chats: Array = []
	var left: Array = []
	var game_over := false
	var winner := -1


func L(c: NetSession) -> Log:
	return c.get_meta("log")


func client(name: String) -> NetSession:
	_n += 1
	var c := NetSession.new()
	c.name = "relay_%d" % _n
	c.identity_path = "user://relay_test_%s.cfg" % name
	c.display_name = name
	var log := Log.new()
	c.set_meta("log", log)
	c.match_updated.connect(func(events: Array, _v: Dictionary, _f: bool) -> void:
		for e in events:
			log.events.append(e["type"])
			if e["type"] == GameEvent.GAME_OVER:
				log.game_over = true
				log.winner = int(e["winner"]))
	c.server_error.connect(func(code: String, r: String) -> void:
		log.errors.append(code)
		if _verbose:
			print("    [%s] error %s (%s)" % [name, code, r]))
	if _verbose:
		c.state_changed.connect(func(s: int) -> void: print("    [%s] state %d t=%d" % [name, s, Time.get_ticks_msec()]))
		c.left_room.connect(func(r: String) -> void: print("    [%s] left %s" % [name, r]))
	c.action_rejected.connect(func(e: String) -> void: log.rejected.append(e))
	c.chat_received.connect(func(f: String, k: String, i: int) -> void: log.chats.append([f, k, i]))
	c.left_room.connect(func(r: String) -> void: log.left.append(r))
	add_child(c)
	c.connect_to_server("relay://test")
	_clients.append(c)
	if not await wait_until(func() -> bool: return c.is_online(), 15.0):
		fail("%s could not reach the broker" % name)
	return c


func _cleanup() -> void:
	for c in _clients:
		if c.in_room():
			c.leave_room()
	await wait(0.4)
	for c in _clients:
		c.disconnect_from_server()
		c.queue_free()
	_clients.clear()
	if _sniffer != null:
		_sniffer.close()
		_sniffer = null
	await wait(0.3)


func room_of(n: int, public := false) -> Array[NetSession]:
	var out: Array[NetSession] = []
	var host := await client("host_%s" % _scenario)
	host.create_room("Relay %s" % _scenario, 4, public)
	check(await wait_until(func() -> bool: return host.in_room(), 15.0), "host created the room")
	out.append(host)
	var code := str(host.room.get("code", ""))
	for i in range(1, n):
		var c := await client("p%d_%s" % [i, _scenario])
		c.join_room(code)
		out.append(c)
	var all_in := await wait_until(func() -> bool:
		for c in out:
			if c.room.get("members", []).size() != n:
				return false
		return true, 20.0)
	check(all_in, "all %d players see each other in the room" % n)
	return out


func start(cs: Array[NetSession]) -> void:
	cs[0].start_game()
	check(await wait_until(func() -> bool:
		for c in cs:
			if not c.in_match():
				return false
		return true, 15.0), "match started everywhere")


func pick(c: NetSession) -> Dictionary:
	for a in c.legal_actions():
		if a["type"] == GameAction.CALL_LAST_CARD:
			return a
	for t in [GameAction.CHOOSE_COLOR, GameAction.PLAY, GameAction.DRAW, GameAction.PASS]:
		for a in c.legal_actions():
			if a["type"] == t:
				return a
	return {}


func play(cs: Array[NetSession], until_over := true, max_seconds := 150.0) -> bool:
	var sent := {}
	var end := Time.get_ticks_msec() + int(max_seconds * 1000)
	var turns := 0
	while Time.get_ticks_msec() < end:
		var over := true
		for c in cs:
			if not L(c).game_over:
				over = false
		if over or (not until_over and turns > 40):
			return true
		for c in cs:
			if not c.in_match():
				continue
			var seq := int(c.view.get("seq", -1))
			if sent.get(c, -2) == seq:
				continue
			var a := pick(c)
			if not a.is_empty():
				sent[c] = seq
				c.send_action(a)
				turns += 1
		await get_tree().process_frame
	return false


func sniff() -> void:
	_sniffer = MqttLink.new()
	_sniffer.message.connect(func(topic: String, text: String) -> void: _sniffed.append(topic + " " + text))
	_sniffer.ready_ok.connect(func() -> void: _sniffer.subscribe("flipside/#"))
	_sniffer.open(0, "sniffer%d" % randi())
	add_child(_SnifferPoller.new(_sniffer))
	await wait_until(func() -> bool: return _sniffer.is_ready(), 10.0)


class _SnifferPoller:
	extends Node
	var link: MqttLink
	func _init(l: MqttLink) -> void:
		link = l
	func _process(_d: float) -> void:
		if link != null:
			link.poll()


# ===========================================================================

func full_match_3() -> void:
	var cs := await room_of(3)
	await start(cs)
	check(await play(cs), "match finished through the relay")
	for c in cs:
		if L(c).events != L(cs[0]).events:
			print("    events %s=%d vs host=%d" % [c.display_name, L(c).events.size(), L(cs[0]).events.size()])
		check(L(c).events == L(cs[0]).events, "%s saw the same events in order" % c.display_name)
		check(L(c).rejected.is_empty(), "no legal move rejected")
	print("        relay match: %d events" % L(cs[0]).events.size())


func illegal_and_private() -> void:
	await sniff()
	var cs := await room_of(3)
	await start(cs)
	await play(cs, false, 20.0)
	# A player who is not the current player tries to move.
	var me := -1
	for i in cs.size():
		if int(cs[i].view["current"]) != int(cs[i].view["you"]) and cs[i].view["phase"] == GameState.Phase.AWAITING_PLAY:
			me = i
			break
	if me != -1:
		var c := cs[me]
		var card: int = c.view["seats"][int(c.view["you"])]["hand"][0]["id"]
		c.send_action(GameAction.play(0, card, CardDefs.CardColor.RED))
		await wait_until(func() -> bool: return not L(c).rejected.is_empty(), 5.0)
		# Usually "not your turn"; if the turn reached this player meanwhile,
		# the card itself may be refused instead. Either way: rejected.
		check(not L(c).rejected.is_empty(), "host rejects the move: %s" % str(L(c).rejected))
	# Nobody listening on the broker can read hands: all game traffic is encrypted.
	await wait(0.5)
	check(_sniffed.size() > 10, "sniffer saw relay traffic (%d)" % _sniffed.size())
	var leaked := 0
	for m in _sniffed:
		if m.contains('"hand"') or m.contains('"legal"') or m.contains("card_id"):
			leaked += 1
	check(leaked == 0, "no readable hands/moves on the broker (%d leaked)" % leaked)


func client_reconnects() -> void:
	var cs := await room_of(3)
	await start(cs)
	var c := cs[2]
	var before: int = c.view["seats"][int(c.view["you"])]["hand_count"]
	# The phone loses its network: socket dropped, the broker fires its last will.
	c._mq.drop()
	check(await wait_until(func() -> bool: return c.is_online() and c.in_match() and c.state == NetSession.State.ONLINE, 30.0), "back in the match after network loss")
	var after: int = c.view["seats"][int(c.view["you"])]["hand_count"]
	check(absi(after - before) <= 3, "same hand after reconnect (%d -> %d)" % [before, after])
	check(await play(cs), "match finishes after the reconnect")


func host_leaves() -> void:
	var cs := await room_of(3)
	cs[0].leave_room()
	check(await wait_until(func() -> bool: return L(cs[1]).left.has("closed") and L(cs[2]).left.has("closed"), 10.0), "players told the room closed")
	check(not cs[1].in_room() and not cs[2].in_room(), "players back in the menu")


func public_listing() -> void:
	var pub := await room_of(2, true)
	var code := str(pub[0].room["code"])
	var priv := await client("private_host")
	priv.create_room("Secret", 4, false)
	await wait_until(func() -> bool: return priv.in_room(), 10.0)
	var finder := await client("finder")
	var got := []
	finder.room_list_received.connect(func(r: Array) -> void: got.assign(r))
	finder.list_rooms()
	await wait_until(func() -> bool: return not got.is_empty(), 6.0)
	var codes := got.map(func(r: Dictionary) -> String: return str(r["code"]))
	check(codes.has(code), "public room listed: %s" % str(codes))
	check(not codes.has(str(priv.room.get("code", ""))), "private room hidden")
	finder.join_room(code)
	check(await wait_until(func() -> bool: return finder.in_room(), 15.0), "joined from the list")
	# Wrong code: nobody hosts it.
	var lost := await client("lost")
	lost.join_room("ZZZZZZ")
	check(await wait_until(func() -> bool: return L(lost).errors.has(Protocol.ERR_ROOM_NOT_FOUND), 15.0), "unknown code reported")


func quick_match_meets() -> void:
	var a := await client("qa")
	var b := await client("qb")
	var c := await client("qc")
	for x in [a, b, c]:
		x.quick_match()
	var met := await wait_until(func() -> bool:
		return a.in_room() and b.in_room() and c.in_room() \
			and a.room["code"] == b.room["code"] and b.room["code"] == c.room["code"], 30.0)
	check(met, "three random players end up in one room")
	check(await wait_until(func() -> bool: return a.in_match() and b.in_match() and c.in_match(), 30.0), "quick match starts")


func chat_and_kick() -> void:
	var cs := await room_of(3)
	cs[1].send_chat("quick", 2)
	check(await wait_until(func() -> bool: return L(cs[2]).chats.size() == 1, 8.0), "chat delivered through the relay")
	cs[0].kick(cs[2].key)
	check(await wait_until(func() -> bool: return L(cs[2]).left.has("kicked"), 8.0), "kick works")
	check(await wait_until(func() -> bool: return cs[0].room.get("members", []).size() == 2, 8.0), "member list updated")


func phone_paused() -> void:
	# Everyone's app is frozen for 15 s (screen locked, other app opened):
	# nobody may be thrown out, and the match carries on afterwards.
	var cs := await room_of(3)
	await start(cs)
	var kicked := [false]
	for c in cs:
		c.left_room.connect(func(_r: String) -> void: kicked[0] = true)
	await wait(1.0)
	OS.delay_msec(15000)
	await wait(1.0)
	check(not kicked[0], "nobody was thrown out after the pause")
	check(await wait_until(func() -> bool:
		for c in cs:
			if not (c.in_match() and c.state == NetSession.State.ONLINE):
				return false
		return true, 40.0), "everyone back online in the match")
	check(cs.all(func(c: NetSession) -> bool: return c.in_room()), "all still in the room")
	check(await play(cs), "match finishes after the pause")
	check(not kicked[0], "nobody thrown out by the end")


func offline_vs_ai() -> void:
	# Single player on one phone: no broker, no network at all.
	var c := NetSession.new()
	c.identity_path = "user://relay_test_offline.cfg"
	c.display_name = "solo"
	var log := Log.new()
	c.set_meta("log", log)
	c.match_updated.connect(func(events: Array, _v: Dictionary, _f: bool) -> void:
		for e in events:
			log.events.append(e["type"])
			if e["type"] == GameEvent.GAME_OVER:
				log.game_over = true
				log.winner = int(e["winner"]))
	add_child(c)
	_clients.append(c)
	c.connect_to_server("local://")
	check(c.is_online(), "offline mode is ready immediately")
	c.create_room("Solo", 4, false)
	check(await wait_until(func() -> bool: return c.in_room(), 5.0), "offline room created")
	c._host.server.config.bot_delay_seconds = 0.02
	c._host.server.config.round_pause_seconds = 0.1
	c._host.server.config.target_score = 120
	for lvl in [AiPlayer.Level.EASY, AiPlayer.Level.HARD, AiPlayer.Level.EXPERT]:
		c.add_bot(lvl)
	check(await wait_until(func() -> bool: return c.room.get("members", []).size() == 4, 5.0), "three AI opponents")
	c.start_game()
	check(await wait_until(func() -> bool: return c.in_match(), 5.0), "offline match started")
	check(await play([c], true, 120.0), "offline match finished")
	print("        offline vs AI: %d events, winner seat %d" % [log.events.size(), log.winner])
