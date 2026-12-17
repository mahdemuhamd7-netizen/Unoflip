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
	await _frames(10)
	await _shot("3_table")
	# Play a few turns from all three seats through the real UI flow.
	var players: Array = [Net, other, third]
	for i in 40:
		for p in players:
			var legal: Array = p.view.get("legal", [])
			for a in legal:
				if a["type"] in [GameAction.PLAY, GameAction.DRAW, GameAction.CHOOSE_COLOR, GameAction.PASS]:
					p.send_action(a)
					break
		await _frames(6)
		if int(Net.view.get("side", 0)) == CardDefs.Side.DARK:
			break
	await _frames(20)
	await _shot("4_table_later")
	_check(Net.in_match(), "still in match after several turns")
