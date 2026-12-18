extends Node
## UI smoke test against a live server: walks menu -> lobby -> table with a
## real second player, renders every screen, and saves screenshots when a
## display is available. Run via tests/ui/run_ui_smoke.sh.

var url := "ws://127.0.0.1:8941"
var shots_dir := ""
var failures := 0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--url="):
			url = a.substr(6)
		if a.begins_with("--shots="):
			shots_dir = a.substr(8)
	GameSettings.set_value("network", "server_url", url)
	GameSettings.set_value("general", "language", "ar")
	Net.identity_path = "user://ui_smoke_identity.cfg"
	Net.display_name = "مهدي"
	Net.avatar = 6
	await get_tree().process_frame # let the root finish adding children
	await _run()
	print("UI smoke: %s" % ("OK" if failures == 0 else "%d failures" % failures))
	get_tree().quit(1 if failures > 0 else 0)


func _check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		print("  FAIL " + msg)


func _wait(cond: Callable, timeout: float = 8.0) -> bool:
	var end := Time.get_ticks_msec() + int(timeout * 1000)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await get_tree().process_frame
	return false


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await _frames(20)
	if shots_dir == "" or DisplayServer.get_name() == "headless":
		return
	var img := get_viewport().get_texture().get_image()
	img.save_png(shots_dir.path_join(name + ".png"))
	print("  shot " + name)


func _scene_name() -> String:
	var s := get_tree().current_scene
	return s.name if s != null else ""


func _run() -> void:
	# Main menu first (screenshot), then the online flow.
	var mm: Node = load("res://scenes/main_menu/main_menu.tscn").instantiate()
	get_tree().root.add_child(mm)
	await _wait_s(2.0)
	await _shot_now("0_main_menu")
	mm.get("_settings").visible = true
	await _wait_s(0.3)
	await _shot_now("0b_settings")
	mm.queue_free()
	# This node is the launched scene; hand "current scene" to the menu so
	# later scene changes replace the menu and not the test itself.
	var menu: Node = load("res://scenes/multiplayer/online_menu.tscn").instantiate()
	get_tree().root.add_child(menu)
	get_tree().current_scene = menu
	_check(await _wait(func() -> bool: return Net.is_online(), 10.0), "menu connects")
	# A public room from another player so the list is not empty.
	var other := NetSession.new()
	other.identity_path = "user://ui_smoke_other.cfg"
	other.display_name = "Sara"
	other.avatar = 3
	add_child(other)
	other.connect_to_server(url)
	await _wait(func() -> bool: return other.is_online())
	other.create_room("غرفة سارة", 4, true)
	await _wait(func() -> bool: return other.in_room())
	Net.list_rooms()
	await _frames(30)
	await _shot("1_online_menu")

	# Join Sara's room -> lobby
	Net.join_room(str(other.room["code"]))
	_check(await _wait(func() -> bool: return _scene_name() == "Lobby"), "lobby opens")
	var third := NetSession.new()
	third.identity_path = "user://ui_smoke_third.cfg"
	third.display_name = "Ali"
	third.avatar = 1
	add_child(third)
	third.connect_to_server(url)
	await _wait(func() -> bool: return third.is_online())
	third.join_room(str(other.room["code"]))
	await _wait(func() -> bool: return Net.room.get("members", []).size() == 3)
	other.send_chat("quick", 0)
	await _shot("2_lobby")

	# Host starts -> table
	other.start_game()
	_check(await _wait(func() -> bool: return _scene_name() == "OnlineTable"), "table opens")
	await _wait_s(2.2) # deal animation
	await _shot("3_table")
	# Play through the real UI flow and photograph animations mid-air.
	var players: Array = [Net, other, third]
	var got_flight := false
	var got_flip := false
	for i in 200:
		var acted := false
		for p in players:
			var legal: Array = p.view.get("legal", [])
			for a in legal:
				if a["type"] in [GameAction.PLAY, GameAction.DRAW, GameAction.CHOOSE_COLOR, GameAction.PASS]:
					var side_before := int(Net.view.get("side", 0))
					p.send_action(a)
					acted = true
					if not got_flight and a["type"] == GameAction.PLAY and p != Net:
						got_flight = true
						await _wait_s(0.22)
						var fx: Node = get_tree().current_scene.get("_fx")
						if fx != null:
							for ch in fx.get_children():
								if ch is Control:
									_check(Rect2(Vector2(-200, -200), Vector2(2320, 1480)).has_point(ch.position), "flying card on screen: %s" % ch.position)
						await _shot_now("4_card_in_flight")
					break
			if acted:
				break
		await _wait_s(0.15)
		if not got_flip and int(Net.view.get("side", 0)) == CardDefs.Side.DARK:
			got_flip = true
			await _wait_s(0.5)
			await _shot_now("5_flip_moment")
			await _wait_s(1.6)
			await _shot_now("6_dark_side")
		if got_flip and got_flight:
			break
	_check(Net.in_match(), "still in match after several turns")

	# Play the online match to the end: places, standings, back to the room.
	var shots_taken := 0
	var steps := 0
	var me_finished_shot := false
	while steps < 3000 and int(Net.view.get("phase", -1)) != GameState.Phase.GAME_OVER:
		var acted2 := false
		for p in players:
			for a in p.view.get("legal", []):
				if a["type"] in [GameAction.CALL_LAST_CARD, GameAction.PLAY, GameAction.CHOOSE_COLOR, GameAction.DRAW, GameAction.PASS]:
					p.send_action(a)
					acted2 = true
					steps += 1
					break
			if acted2:
				break
		await _wait_s(0.12 if acted2 else 0.3)
		if steps > 0 and steps % 60 == 0 and shots_taken < 3:
			shots_taken += 1
			await _shot_now("12_online_%d" % shots_taken)
		if not me_finished_shot and (Net.view.get("places", []) as Array).map(func(x: Variant) -> int: return int(x)).has(int(Net.view.get("you", -1))) and int(Net.view.get("phase", -1)) != GameState.Phase.GAME_OVER:
			me_finished_shot = true
			await _wait_s(1.0)
			await _shot_now("13_me_finished_others_play")
	_check(int(Net.view.get("phase", -1)) == GameState.Phase.GAME_OVER, "online match reaches the end (%d steps)" % steps)
	_check((Net.view.get("places", []) as Array).size() == 3, "all three got a place")
	await _wait_s(2.5)
	await _shot_now("14_standings")
	# Everyone sees the same result.
	_check(other.view.get("places", []) == Net.view.get("places", []), "same standings for everybody")
	# Back to the room and a rematch.
	await _wait_s(1.0)
	other.start_game()
	_check(await _wait(func() -> bool: return Net.in_match() and int(Net.view.get("phase", -1)) != GameState.Phase.GAME_OVER, 10.0), "rematch starts")
	await _wait_s(2.0)
	await _shot_now("15_rematch")

	# Single player vs computer, started from the main menu.
	Net.leave_room()
	await _wait_s(0.5)
	var menu2: Node = load("res://scenes/main_menu/main_menu.tscn").instantiate()
	get_tree().root.add_child(menu2)
	var old := get_tree().current_scene
	get_tree().current_scene = menu2
	if old != null and old != menu2:
		old.queue_free()
	await _wait_s(0.5)
	menu2.call("_start_solo", 3, AiPlayer.Level.HARD)
	_check(await _wait(func() -> bool: return _scene_name() == "OnlineTable", 8.0), "solo table opens")
	_check(Net.is_local(), "solo runs offline")
	await _wait_s(2.5)
	# Double tap: first tap only lifts the card, the second one plays it.
	var me := int(Net.view.get("you", 0))
	var tapped_ok := false
	for tries in 120:
		var target := -1
		for a in Net.view.get("legal", []):
			if a["type"] == GameAction.PLAY:
				for h in Net.view["seats"][me]["hand"]:
					if int(h["id"]) == int(a["card_id"]) and not CardDefs.is_wild_kind(int(h["face"].get("k", -1))):
						target = int(a["card_id"])
		if target != -1:
			var hand: HandFan = get_tree().current_scene.get("_hand")
			hand.call("_on_card_tap", target)
			await _wait_s(0.6)
			_check(hand.card_by_id(target) != null, "first tap does not play the card")
			await _shot_now("8_card_lifted")
			hand.call("_on_card_tap", target)
			_check(await _wait(func() -> bool: return hand.card_by_id(target) == null, 4.0), "second tap plays the card")
			tapped_ok = true
			break
		for a in Net.view.get("legal", []):
			if a["type"] == GameAction.DRAW or a["type"] == GameAction.PASS:
				Net.send_action(a)
				break
		await _wait_s(0.5)
	if not tapped_ok:
		print("double tap debug: phase=%s you=%s cur=%s legal=%s" % [Net.view.get("phase"), Net.view.get("you"), Net.view.get("current"), Net.view.get("legal")])
	_check(tapped_ok, "found a card to double tap")
	# Chat: panel, then an emoji and a phrase pop up on the table.
	var table := get_tree().current_scene
	(table.get("_chat_panel") as Control).visible = true
	await _wait_s(0.4)
	await _shot_now("9_chat_panel")
	(table.get("_chat_panel") as Control).visible = false
	var keys: Array = []
	for st in Net.view["seats"]:
		keys.append(str(st.get("key", "")))
	table.call("_on_chat", keys[(me + 1) % keys.size()], "emoji", 1)
	table.call("_on_chat", keys[(me + 2) % keys.size()], "quick", 9)
	table.call("_on_chat", keys[me], "emoji", 11)
	await _wait_s(0.6)
	await _shot_now("10_chat_pops")
	table.call("_on_chat", keys[(me + 1) % keys.size()], "throw", EmojiFx.PARTY * Protocol.THROW_SEATS + me)
	table.call("_on_chat", keys[me], "throw", EmojiFx.HEART * Protocol.THROW_SEATS + (me + 2) % keys.size())
	table.call("_open_react_menu", (me + 3) % keys.size())
	await _wait_s(0.75)
	await _shot_now("11_emoji_thrown")
	for i in 30:
		for a in Net.view.get("legal", []):
			if a["type"] in [GameAction.PLAY, GameAction.DRAW, GameAction.CHOOSE_COLOR, GameAction.PASS]:
				Net.send_action(a)
				break
		await _wait_s(0.4)
	await _shot_now("7_solo_vs_ai")
	_check(Net.in_match() or int(Net.view.get("phase", 0)) >= GameState.Phase.ROUND_OVER, "solo match running")


func _wait_s(t: float) -> void:
	await get_tree().create_timer(t).timeout


func _shot_now(name: String) -> void:
	if shots_dir == "" or DisplayServer.get_name() == "headless":
		return
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(shots_dir.path_join(name + ".png"))
	print("  shot " + name)
