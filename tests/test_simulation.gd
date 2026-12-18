extends TestCase
## Plays many full matches with random legal moves and checks invariants
## after every action. Catches rule bugs that hand-built tests miss.

const MATCHES := 120
const MAX_ACTIONS := 20000


func test_random_matches_keep_invariants() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	var finished := 0
	var flips := 0
	for m in MATCHES:
		var n := 2 + (m % 4) # 2..5 players
		var places_mode := (m / 4) % 2 == 0
		var names := []
		for i in n:
			names.append("bot%d" % i)
		var e := RulesEngine.new()
		var rs := RuleSet.new()
		rs.play_for_places = places_mode
		e.new_match(names, 1000 + m, rs)
		var s := e.state
		var steps := 0
		while s.phase != GameState.Phase.GAME_OVER and steps < MAX_ACTIONS:
			steps += 1
			if s.phase == GameState.Phase.ROUND_OVER:
				_apply(e, GameAction.next_round())
				continue
			# Occasionally let a random player call or catch first.
			var actor := s.color_chooser if s.phase == GameState.Phase.AWAITING_COLOR else s.current
			var extra := rng.randi_range(0, n - 1)
			var extra_actions := e.legal_actions(extra)
			for a in extra_actions:
				if (a["type"] == GameAction.CATCH or a["type"] == GameAction.CALL_LAST_CARD) and rng.randf() < 0.5:
					_apply(e, a)
					break
			var actions := e.legal_actions(actor)
			var main: Array[Dictionary] = []
			for a in actions:
				if a["type"] != GameAction.CATCH and a["type"] != GameAction.CALL_LAST_CARD:
					main.append(a)
			if main.is_empty():
				# Nothing to play and nothing to draw (all cards in hands): the
				# engine must still offer an action, otherwise the game is stuck.
				fail("match %d stuck: phase %d, current %d" % [m, s.phase, s.current])
				break
			var before_side := s.side
			_apply(e, main[rng.randi_range(0, main.size() - 1)])
			if s.side != before_side:
				flips += 1
			if failures.size() > 5:
				return
		if s.phase == GameState.Phase.GAME_OVER:
			finished += 1
			if places_mode:
				var seen := {}
				for x in s.places:
					seen[x] = true
				assert_eq(seen.size(), n, "every player got a place")
				assert_eq(s.winner, s.places[0], "winner is first place")
			else:
				assert_true(s.players[s.winner].score >= e.rules.target_score, "winner reached target")
	assert_eq(finished, MATCHES, "all matches finished")
	assert_true(flips > 0, "flips happened")
	print("        simulated %d matches, %d flips" % [finished, flips])


func _apply(e: RulesEngine, a: Dictionary) -> void:
	var r := e.apply(a)
	if not r.ok:
		fail("legal action rejected %s -> %s" % [str(a), r.error])
		return
	var err := e.state.check_integrity()
	if err != "":
		fail("integrity: " + err)
	var s := e.state
	if s.phase == GameState.Phase.AWAITING_PLAY or s.phase == GameState.Phase.AWAITING_DRAWN_DECISION:
		if s.active_color == CardDefs.CardColor.WILD:
			fail("no active color while playing")
		if not CardDefs.colors_for_side(s.side).has(s.active_color):
			fail("active color from wrong side")
	for ps in s.players:
		if s.phase == GameState.Phase.AWAITING_PLAY and s.is_finished(s.current):
			fail("finished player has the turn")
		if ps.hand.is_empty() and not s.is_finished(s.players.find(ps)) and s.phase != GameState.Phase.ROUND_OVER and s.phase != GameState.Phase.GAME_OVER:
			fail("empty hand but round not over")
