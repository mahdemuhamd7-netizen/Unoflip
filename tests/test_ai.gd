extends TestCase
## AI levels: always legal, and stronger levels win more rounds.

func _round_winner(levels: Array, seed: int) -> int:
	var e := RulesEngine.new()
	var names := []
	for i in levels.size():
		names.append("ai%d" % i)
	e.new_match(names, seed)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	for step in 3000:
		var s := e.state
		if s.phase == GameState.Phase.ROUND_OVER or s.phase == GameState.Phase.GAME_OVER:
			return s.winner
		var actor := s.color_chooser if s.phase == GameState.Phase.AWAITING_COLOR else s.current
		var a := AiPlayer.choose(e, actor, levels[actor], rng)
		if a.is_empty():
			fail("AI returned no action")
			return -1
		var r := e.apply(a)
		if not r.ok:
			fail("AI chose an illegal action %s: %s" % [a, r.error])
			return -1
		# Bots catch players who forget to call (vulnerable is cleared on next action anyway).
		if s.vulnerable_player != -1:
			for p in levels.size():
				if p != s.vulnerable_player and e.can_catch(p, s.vulnerable_player) and rng.randf() < AiPlayer.catch_chance(levels[p]):
					e.apply(GameAction.catch_player(p, s.vulnerable_player))
					break
	fail("round did not finish")
	return -1


func test_ai_always_legal_all_levels() -> void:
	for lvl in 4:
		for g in 15:
			_round_winner([lvl, lvl, lvl], 500 + lvl * 100 + g)


func test_expert_beats_easy() -> void:
	var wins := 0
	var games := 200
	for g in games:
		# Alternate seats so nobody profits from going first.
		var expert_seat := g % 2
		var levels := [AiPlayer.Level.EASY, AiPlayer.Level.EASY]
		levels[expert_seat] = AiPlayer.Level.EXPERT
		if _round_winner(levels, 9000 + g) == expert_seat:
			wins += 1
	print("        expert won %d / %d rounds against easy" % [wins, games])
	assert_true(wins > games * 0.55, "expert should clearly beat easy (%d/%d)" % [wins, games])


func test_hard_beats_normal() -> void:
	var wins := 0
	var games := 300
	for g in games:
		var seat := g % 2
		var levels := [AiPlayer.Level.NORMAL, AiPlayer.Level.NORMAL]
		levels[seat] = AiPlayer.Level.HARD
		if _round_winner(levels, 30000 + g) == seat:
			wins += 1
	print("        hard won %d / %d rounds against normal" % [wins, games])
	assert_true(wins >= games * 0.5, "hard should not lose to normal (%d/%d)" % [wins, games])
