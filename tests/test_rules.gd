extends TestCase
## Rule-by-rule tests on hand-built positions.

const K := CardDefs.Kind
const C := CardDefs.CardColor
const L := CardDefs.Side.LIGHT
const D := CardDefs.Side.DARK
const P := GameState.Phase

var e: RulesEngine
var s: GameState
var _classic := false # classic rounds to a target score instead of places


## Fresh match with every card back in the draw pile, so a test can build
## an exact position.
func _setup(players: int = 3, side: int = L) -> void:
	e = RulesEngine.new()
	var names := []
	for i in players:
		names.append("P%d" % i)
	var r := RuleSet.new()
	r.play_for_places = not _classic
	_classic = false
	e.new_match(names, 1234, r)
	s = e.state
	s.draw_pile.clear()
	s.discard_pile.clear()
	for ps in s.players:
		ps.hand.clear()
		ps.called_last_card = false
	for c in s.cards:
		s.draw_pile.append(c.id)
	s.side = side
	s.direction = 1
	s.current = 0
	s.phase = P.AWAITING_PLAY
	s.vulnerable_player = GameState.NO_PLAYER
	s.drawn_card_id = GameState.NO_CARD


func _take(kind: int, color: int = C.WILD, number: int = -1, side: int = -1) -> int:
	var sd := s.side if side == -1 else side
	for id in s.draw_pile:
		var f := s.cards[id].face(sd)
		if f.kind == kind and (color == C.WILD or f.color == color) and (number == -1 or f.number == number):
			s.draw_pile.erase(id)
			return id
	fail("no card %d/%d/%d available" % [kind, color, number])
	return -1


func _give(p: int, ids: Array) -> void:
	for id in ids:
		s.players[p].hand.append(id)


func _top(id: int) -> void:
	s.discard_pile.append(id)
	s.active_color = s.face_of(id).color


func _ok(action: Dictionary) -> Array:
	var r := e.apply(action)
	if not r.ok:
		fail("action %s rejected: %s" % [str(action), r.error])
	assert_eq(s.check_integrity(), "", "integrity")
	return r.events


func _has_event(events: Array, type: String) -> bool:
	for ev in events:
		if ev["type"] == type:
			return true
	return false


# --- setup -----------------------------------------------------------------

func test_initial_deal() -> void:
	for n in [2, 4, 5]:
		var eng := RulesEngine.new()
		var names := []
		for i in n:
			names.append("x")
		eng.new_match(names, 99 + n)
		var st := eng.state
		for ps in st.players:
			assert_true(ps.hand.size() >= 7, "7 cards dealt")
		assert_eq(st.discard_pile.size(), 1, "one starting card")
		assert_eq(st.side, L, "starts on light side")
		var k := st.top_face().kind
		assert_true(k != K.WILD_DRAW_TWO and k != K.FLIP, "bad starting card returned")
		assert_eq(st.check_integrity(), "", "integrity")


func test_starting_cards_across_seeds() -> void:
	# Exercise every starting-card branch across many seeds.
	for seed in 200:
		var eng := RulesEngine.new()
		eng.new_match(["a", "b", "c"], seed)
		var st := eng.state
		var k := st.top_face().kind
		if k == K.WILD:
			assert_eq(st.phase, P.AWAITING_COLOR, "wild start asks color")
			assert_eq(st.color_chooser, 0, "first player chooses")
		else:
			assert_eq(st.phase, P.AWAITING_PLAY, "play phase")
		if k == K.REVERSE:
			assert_eq(st.direction, -1, "reverse start")
			assert_eq(st.current, st.dealer, "dealer starts after reverse")
		if k == K.SKIP:
			assert_eq(st.current, 1, "first player skipped")
		if k == K.DRAW_ONE:
			assert_eq(st.players[0].hand.size(), 8, "first player drew one")
			assert_eq(st.current, 1, "and was skipped")


# --- legality --------------------------------------------------------------

func test_matching_rules() -> void:
	_setup()
	var red5 := _take(K.NUMBER, C.RED, 5)
	_top(red5)
	var red2 := _take(K.NUMBER, C.RED, 2)
	var blue5 := _take(K.NUMBER, C.BLUE, 5)
	var blue7 := _take(K.NUMBER, C.BLUE, 7)
	var wild := _take(K.WILD)
	var blue_skip := _take(K.SKIP, C.BLUE)
	_give(0, [red2, blue5, blue7, wild, blue_skip])
	assert_true(e.is_legal_play(0, red2), "same color")
	assert_true(e.is_legal_play(0, blue5), "same number")
	assert_false(e.is_legal_play(0, blue7), "no match")
	assert_true(e.is_legal_play(0, wild), "wild always")
	assert_false(e.is_legal_play(0, blue_skip), "skip on number")


func test_action_matches_same_action() -> void:
	_setup()
	_top(_take(K.SKIP, C.RED))
	var blue_skip := _take(K.SKIP, C.BLUE)
	var blue_rev := _take(K.REVERSE, C.BLUE)
	_give(0, [blue_skip, blue_rev])
	assert_true(e.is_legal_play(0, blue_skip), "skip on skip")
	assert_false(e.is_legal_play(0, blue_rev), "reverse on skip")


func test_wild_draw_two_restriction() -> void:
	_setup()
	_top(_take(K.NUMBER, C.RED, 3))
	var wd2 := _take(K.WILD_DRAW_TWO)
	var red9 := _take(K.NUMBER, C.RED, 9)
	_give(0, [wd2, red9])
	assert_false(e.is_legal_play(0, wd2), "blocked while holding red")
	s.players[0].hand.erase(red9)
	_give(0, [_take(K.NUMBER, C.BLUE, 3)]) # number match is fine, not color
	assert_true(e.is_legal_play(0, wd2), "allowed without active color")


func test_wild_play_sets_color_and_requires_it() -> void:
	_setup()
	_top(_take(K.NUMBER, C.RED, 3))
	var wild := _take(K.WILD)
	_give(0, [wild, _take(K.NUMBER, C.GREEN, 1)])
	var r := e.apply(GameAction.play(0, wild))
	assert_eq(r.error, RulesEngine.ERR_COLOR_REQUIRED, "color required")
	r = e.apply(GameAction.play(0, wild, C.PINK))
	assert_eq(r.error, RulesEngine.ERR_COLOR_REQUIRED, "dark color invalid on light side")
	_ok(GameAction.play(0, wild, C.GREEN))
	assert_eq(s.active_color, C.GREEN, "color set")
	assert_eq(s.current, 1, "next player")


func test_illegal_actions_do_not_mutate() -> void:
	_setup()
	_top(_take(K.NUMBER, C.RED, 3))
	var blue7 := _take(K.NUMBER, C.BLUE, 7)
	var red1 := _take(K.NUMBER, C.RED, 1)
	_give(0, [blue7, red1])
	_give(1, [_take(K.NUMBER, C.RED, 4)])
	var before := JSON.stringify(s.to_dict())
	assert_eq(e.apply(GameAction.play(0, blue7)).error, RulesEngine.ERR_ILLEGAL_CARD)
	assert_eq(e.apply(GameAction.play(1, s.players[1].hand[0])).error, RulesEngine.ERR_NOT_YOUR_TURN)
	assert_eq(e.apply(GameAction.play(0, 9999)).error, RulesEngine.ERR_CARD_NOT_IN_HAND)
	assert_eq(e.apply(GameAction.draw(0)).error, RulesEngine.ERR_MUST_PLAY)
	assert_eq(e.apply(GameAction.pass_turn(0)).error, RulesEngine.ERR_WRONG_PHASE)
	assert_eq(e.apply(GameAction.choose_color(0, C.RED)).error, RulesEngine.ERR_WRONG_PHASE)
	assert_eq(e.apply({"type": "play", "player": 7}).error, RulesEngine.ERR_BAD_PLAYER)
	assert_eq(e.apply({"type": "cheat", "player": 0}).error, RulesEngine.ERR_UNKNOWN_ACTION)
	assert_eq(JSON.stringify(s.to_dict()), before, "state unchanged")


# --- light side actions -----------------------------------------------------

func test_draw_one_skips_next() -> void:
	_setup()
	_top(_take(K.NUMBER, C.RED, 3))
	var d1 := _take(K.DRAW_ONE, C.RED)
	_give(0, [d1, _take(K.NUMBER, C.BLUE, 1)])
	_give(1, [_take(K.NUMBER, C.BLUE, 2)])
	_ok(GameAction.play(0, d1))
	assert_eq(s.players[1].hand.size(), 2, "victim drew 1")
	assert_eq(s.current, 2, "victim skipped")


func test_reverse_three_players() -> void:
	_setup(3)
	_top(_take(K.NUMBER, C.RED, 3))
	var rev := _take(K.REVERSE, C.RED)
	_give(0, [rev, _take(K.NUMBER, C.BLUE, 1)])
	_ok(GameAction.play(0, rev))
	assert_eq(s.direction, -1, "reversed")
	assert_eq(s.current, 2, "goes to previous player")


func test_reverse_two_players_acts_as_skip() -> void:
	_setup(2)
	_top(_take(K.NUMBER, C.RED, 3))
	var rev := _take(K.REVERSE, C.RED)
	_give(0, [rev, _take(K.NUMBER, C.BLUE, 1)])
	_give(1, [_take(K.NUMBER, C.BLUE, 2)])
	_ok(GameAction.play(0, rev))
	assert_eq(s.current, 0, "same player again")


func test_skip() -> void:
	_setup(4)
	_top(_take(K.NUMBER, C.RED, 3))
	var sk := _take(K.SKIP, C.RED)
	_give(0, [sk, _take(K.NUMBER, C.BLUE, 1)])
	_ok(GameAction.play(0, sk))
	assert_eq(s.current, 2, "player 1 skipped")


func test_wild_draw_two() -> void:
	_setup()
	_top(_take(K.NUMBER, C.RED, 3))
	var wd2 := _take(K.WILD_DRAW_TWO)
	_give(0, [wd2, _take(K.NUMBER, C.BLUE, 1)])
	_ok(GameAction.play(0, wd2, C.YELLOW))
	assert_eq(s.players[1].hand.size(), 2, "drew 2")
	assert_eq(s.current, 2, "skipped")
	assert_eq(s.active_color, C.YELLOW, "color")


# --- flip -------------------------------------------------------------------

func test_flip_turns_everything_over() -> void:
	_setup()
	var bottom := _take(K.NUMBER, C.RED, 4)
	# Make sure the card that will surface on the dark side is not wild.
	while s.cards[bottom].dark.is_wild():
		s.draw_pile.append(bottom)
		bottom = _take(K.NUMBER, C.RED, 4)
	_top(bottom)
	_top(_take(K.NUMBER, C.RED, 6))
	var flip := _take(K.FLIP, C.RED)
	_give(0, [flip, _take(K.NUMBER, C.BLUE, 1)])
	var draw_top_before: int = s.draw_pile.back()
	var draw_bottom_before: int = s.draw_pile.front()
	var events := _ok(GameAction.play(0, flip))
	assert_eq(s.side, D, "dark side")
	assert_eq(s.discard_pile.front(), flip, "flip card now at the bottom")
	assert_eq(s.top_card_id(), bottom, "old bottom card on top")
	assert_eq(s.active_color, s.cards[bottom].dark.color, "color from dark face")
	assert_eq(s.draw_pile.back(), draw_bottom_before, "draw pile turned over")
	assert_eq(s.draw_pile.front(), draw_top_before, "draw pile turned over")
	assert_eq(s.current, 1, "next player")
	assert_true(_has_event(events, GameEvent.FLIPPED), "flip event")
	# Hands are now read from their dark faces.
	var id: int = s.players[0].hand[0]
	assert_true(s.face_of(id).equals(s.cards[id].dark), "hand shows dark side")


func test_flip_revealing_wild_asks_flipper_for_color() -> void:
	_setup()
	var wild := -1
	for id in s.draw_pile:
		if s.cards[id].dark.kind == K.WILD and not s.cards[id].light.is_wild():
			wild = id
			break
	assert_true(wild != -1, "found card with dark wild")
	s.draw_pile.erase(wild)
	_top(wild)
	var flip := _take(K.FLIP, s.cards[wild].light.color)
	_give(0, [flip, _take(K.NUMBER, C.BLUE, 1)])
	_ok(GameAction.play(0, flip))
	assert_eq(s.phase, P.AWAITING_COLOR, "awaiting color")
	assert_eq(s.color_chooser, 0, "flipper chooses")
	assert_eq(e.apply(GameAction.choose_color(0, C.RED)).error, RulesEngine.ERR_COLOR_REQUIRED, "light color invalid")
	_ok(GameAction.choose_color(0, C.TEAL))
	assert_eq(s.active_color, C.TEAL)
	assert_eq(s.current, 1, "turn passes after choosing")


func test_flip_back_to_light() -> void:
	_setup(3, D)
	_top(_take(K.NUMBER, C.PINK, 2))
	var flip := _take(K.FLIP, C.PINK)
	_give(0, [flip, _take(K.NUMBER, C.TEAL, 1)])
	_ok(GameAction.play(0, flip))
	assert_eq(s.side, L, "back to light")


# --- dark side actions --------------------------------------------------------

func test_draw_five() -> void:
	_setup(3, D)
	_top(_take(K.NUMBER, C.PINK, 2))
	var d5 := _take(K.DRAW_FIVE, C.PINK)
	_give(0, [d5, _take(K.NUMBER, C.TEAL, 1)])
	_ok(GameAction.play(0, d5))
	assert_eq(s.players[1].hand.size(), 5, "drew 5")
	assert_eq(s.current, 2, "skipped")


func test_skip_everyone() -> void:
	_setup(4, D)
	_top(_take(K.NUMBER, C.PINK, 2))
	var se := _take(K.SKIP_EVERYONE, C.PINK)
	_give(0, [se, _take(K.NUMBER, C.TEAL, 1)])
	_ok(GameAction.play(0, se))
	assert_eq(s.current, 0, "same player plays again")
	assert_eq(s.phase, P.AWAITING_PLAY)


func test_wild_draw_color() -> void:
	_setup(3, D)
	_top(_take(K.NUMBER, C.PINK, 2))
	var wdc := _take(K.WILD_DRAW_COLOR)
	_give(0, [wdc, _take(K.NUMBER, C.TEAL, 1)])
	_ok(GameAction.play(0, wdc, C.ORANGE))
	var hand := s.players[1].hand
	assert_true(hand.size() >= 1, "drew at least one")
	assert_eq(s.face_of(hand.back()).color, C.ORANGE, "stopped on chosen color")
	for i in hand.size() - 1:
		assert_true(s.face_of(hand[i]).color != C.ORANGE, "no earlier orange")
	assert_eq(s.current, 2, "victim skipped")


func test_wild_draw_color_restriction() -> void:
	_setup(3, D)
	_top(_take(K.NUMBER, C.PINK, 2))
	var wdc := _take(K.WILD_DRAW_COLOR)
	_give(0, [wdc, _take(K.NUMBER, C.PINK, 8)])
	assert_false(e.is_legal_play(0, wdc), "blocked while holding pink")


# --- drawing ------------------------------------------------------------------

func test_draw_playable_then_pass_or_play() -> void:
	_setup()
	_top(_take(K.NUMBER, C.RED, 3))
	_give(0, [_take(K.NUMBER, C.BLUE, 7)])
	var red8 := _take(K.NUMBER, C.RED, 8)
	s.draw_pile.append(red8) # next card drawn
	_ok(GameAction.draw(0))
	assert_eq(s.phase, P.AWAITING_DRAWN_DECISION, "may play drawn card")
	assert_eq(s.drawn_card_id, red8)
	var other: int = s.players[0].hand[0]
	assert_eq(e.apply(GameAction.play(0, other)).error, RulesEngine.ERR_ONLY_DRAWN_CARD)
	_ok(GameAction.play(0, red8))
	assert_eq(s.current, 1)


func test_draw_unplayable_ends_turn() -> void:
	_setup()
	_top(_take(K.NUMBER, C.RED, 3))
	_give(0, [_take(K.NUMBER, C.BLUE, 7)])
	s.draw_pile.append(_take(K.NUMBER, C.GREEN, 8))
	_ok(GameAction.draw(0))
	assert_eq(s.current, 1, "turn over")
	assert_eq(s.players[0].hand.size(), 2)


func test_pass_after_drawing() -> void:
	_setup()
	_top(_take(K.NUMBER, C.RED, 3))
	_give(0, [_take(K.NUMBER, C.BLUE, 7)])
	s.draw_pile.append(_take(K.NUMBER, C.RED, 8))
	_ok(GameAction.draw(0))
	_ok(GameAction.pass_turn(0))
	assert_eq(s.current, 1)
	assert_eq(s.players[0].hand.size(), 2, "kept the card")


func test_reshuffle_when_draw_pile_empty() -> void:
	_setup()
	# Move the whole draw pile to the discard pile under a red 3.
	var red3 := _take(K.NUMBER, C.RED, 3)
	var blue7 := _take(K.NUMBER, C.BLUE, 7)
	for id in s.draw_pile.duplicate():
		s.discard_pile.append(id)
	s.draw_pile.clear()
	_top(red3)
	_give(0, [blue7])
	var events := _ok(GameAction.draw(0))
	assert_true(_has_event(events, GameEvent.DECK_RESHUFFLED), "reshuffled")
	assert_eq(s.top_card_id(), red3, "top card kept")
	assert_eq(s.discard_pile.size(), 1)


# --- last card ------------------------------------------------------------------

func test_forgot_to_call_and_caught() -> void:
	_setup()
	_top(_take(K.NUMBER, C.RED, 3))
	var red4 := _take(K.NUMBER, C.RED, 4)
	_give(0, [red4, _take(K.NUMBER, C.BLUE, 7)])
	_give(1, [_take(K.NUMBER, C.GREEN, 1)])
	_ok(GameAction.play(0, red4))
	assert_eq(s.vulnerable_player, 0, "vulnerable")
	assert_true(e.can_catch(1, 0))
	assert_false(e.can_catch(0, 0), "cannot catch yourself")
	_ok(GameAction.catch_player(1, 0))
	assert_eq(s.players[0].hand.size(), 3, "penalty 2")
	assert_eq(s.vulnerable_player, GameState.NO_PLAYER)


func test_called_cannot_be_caught() -> void:
	_setup()
	_top(_take(K.NUMBER, C.RED, 3))
	var red4 := _take(K.NUMBER, C.RED, 4)
	_give(0, [red4, _take(K.NUMBER, C.BLUE, 7)])
	_ok(GameAction.call_last_card(0))
	_ok(GameAction.play(0, red4))
	assert_eq(s.vulnerable_player, GameState.NO_PLAYER)
	assert_eq(e.apply(GameAction.catch_player(1, 0)).error, RulesEngine.ERR_CANNOT_CATCH)


func test_late_call_still_saves_before_catch() -> void:
	_setup()
	_top(_take(K.NUMBER, C.RED, 3))
	var red4 := _take(K.NUMBER, C.RED, 4)
	_give(0, [red4, _take(K.NUMBER, C.BLUE, 7)])
	_ok(GameAction.play(0, red4))
	_ok(GameAction.call_last_card(0))
	assert_false(e.can_catch(1, 0), "safe after calling")


func test_catch_window_closes_when_next_player_acts() -> void:
	_setup()
	_top(_take(K.NUMBER, C.RED, 3))
	var red4 := _take(K.NUMBER, C.RED, 4)
	_give(0, [red4, _take(K.NUMBER, C.BLUE, 7)])
	var red5 := _take(K.NUMBER, C.RED, 5)
	_give(1, [red5, _take(K.NUMBER, C.GREEN, 1)])
	_ok(GameAction.play(0, red4))
	_ok(GameAction.play(1, red5))
	assert_false(e.can_catch(2, 0), "window closed")


func test_cannot_call_with_many_cards() -> void:
	_setup()
	_top(_take(K.NUMBER, C.RED, 3))
	_give(0, [_take(K.NUMBER, C.RED, 4), _take(K.NUMBER, C.BLUE, 7), _take(K.NUMBER, C.BLUE, 8)])
	assert_eq(e.apply(GameAction.call_last_card(0)).error, RulesEngine.ERR_CANNOT_CALL)


# --- round end and scoring ------------------------------------------------------

func test_round_scoring() -> void:
	_classic = true
	_setup(3)
	_top(_take(K.NUMBER, C.RED, 3))
	var last := _take(K.NUMBER, C.RED, 9)
	_give(0, [last])
	s.players[0].called_last_card = true
	_give(1, [_take(K.NUMBER, C.BLUE, 7), _take(K.WILD)])          # 7 + 40
	_give(2, [_take(K.SKIP, C.GREEN), _take(K.WILD_DRAW_TWO)])    # 20 + 50
	var events := _ok(GameAction.play(0, last))
	assert_eq(s.phase, P.ROUND_OVER)
	assert_eq(s.winner, 0)
	assert_eq(s.players[0].score, 117, "points")
	assert_true(_has_event(events, GameEvent.ROUND_OVER))


func test_last_card_draw_still_applies() -> void:
	_classic = true
	_setup(3)
	_top(_take(K.NUMBER, C.RED, 3))
	var d1 := _take(K.DRAW_ONE, C.RED)
	_give(0, [d1])
	s.players[0].called_last_card = true
	var blue7 := _take(K.NUMBER, C.BLUE, 7)
	_give(1, [blue7])
	var next_draw: int = s.draw_pile.back()
	_ok(GameAction.play(0, d1))
	assert_eq(s.players[1].hand.size(), 2, "next player drew")
	assert_eq(s.players[0].score, 7 + s.face_of(next_draw).points(), "drawn card scored")


func test_game_over_and_next_round() -> void:
	_classic = true
	_setup(2)
	s.players[0].score = 495
	_top(_take(K.NUMBER, C.RED, 3))
	var last := _take(K.NUMBER, C.RED, 9)
	_give(0, [last])
	s.players[0].called_last_card = true
	_give(1, [_take(K.NUMBER, C.BLUE, 7)])
	var events := _ok(GameAction.play(0, last))
	assert_eq(s.phase, P.GAME_OVER, "reached 500")
	assert_true(_has_event(events, GameEvent.GAME_OVER))
	assert_eq(e.apply(GameAction.next_round()).error, RulesEngine.ERR_WRONG_PHASE, "game finished")


func test_next_round_rotates_dealer() -> void:
	_classic = true
	_setup(3)
	_top(_take(K.NUMBER, C.RED, 3))
	var last := _take(K.NUMBER, C.RED, 9)
	_give(0, [last])
	s.players[0].called_last_card = true
	_give(1, [_take(K.NUMBER, C.BLUE, 7)])
	_ok(GameAction.play(0, last))
	var dealer := s.dealer
	_ok(GameAction.next_round())
	assert_eq(s.dealer, posmod(dealer + 1, 3), "dealer rotates")
	assert_eq(s.round_number, 2)
	assert_eq(s.side, L, "new round starts light")
	assert_eq(s.players[0].score, 7, "score kept")


# --- playing on for places ---------------------------------------------------

func test_first_out_takes_first_place_and_others_play_on() -> void:
	_setup(4)
	_top(_take(K.NUMBER, C.RED, 3))
	var last := _take(K.NUMBER, C.RED, 9)
	_give(0, [last])
	s.players[0].called_last_card = true
	for p in [1, 2, 3]:
		_give(p, [_take(K.NUMBER, C.BLUE, p), _take(K.NUMBER, C.GREEN, p)])
	var events := _ok(GameAction.play(0, last))
	assert_true(_has_event(events, GameEvent.PLAYER_FINISHED), "finished event")
	assert_eq(s.places, [0] as Array[int], "first place")
	assert_eq(s.phase, P.AWAITING_PLAY, "the others play on")
	assert_eq(s.current, 1)
	# Turn order now skips the finished player.
	s.direction = -1
	assert_eq(s.next_index(1), 3, "seat 0 is skipped")


func test_places_until_one_left() -> void:
	_setup(3)
	_top(_take(K.NUMBER, C.RED, 3))
	var a := _take(K.NUMBER, C.RED, 9)
	_give(0, [a])
	s.players[0].called_last_card = true
	var b := _take(K.NUMBER, C.RED, 8)
	_give(1, [b])
	s.players[1].called_last_card = true
	_give(2, [_take(K.NUMBER, C.BLUE, 7), _take(K.NUMBER, C.BLUE, 5)])
	_ok(GameAction.play(0, a))
	assert_eq(s.current, 1)
	var events := _ok(GameAction.play(1, b))
	assert_eq(s.phase, P.GAME_OVER, "match over when one player is left")
	assert_eq(s.places, [0, 1, 2] as Array[int], "1st, 2nd, last")
	assert_eq(s.winner, 0)
	assert_true(_has_event(events, GameEvent.GAME_OVER))
	assert_eq(s.make_view(2)["places"], [0, 1, 2], "places in the view")


func test_finished_players_skip_effects() -> void:
	_setup(4)
	_top(_take(K.NUMBER, C.RED, 3))
	var skip := _take(K.SKIP, C.RED)
	_give(0, [skip])
	s.players[0].called_last_card = true
	for p in [1, 2, 3]:
		_give(p, [_take(K.NUMBER, C.BLUE, p), _take(K.NUMBER, C.GREEN, p)])
	_ok(GameAction.play(0, skip))
	assert_eq(s.current, 2, "last card's skip still works")
	# Skip everyone played as a last card passes the turn on.
	_setup(4, D)
	_top(_take(K.NUMBER, C.PINK, 2))
	var se := _take(K.SKIP_EVERYONE, C.PINK)
	_give(0, [se])
	s.players[0].called_last_card = true
	for p in [1, 2, 3]:
		_give(p, [_take(K.NUMBER, C.TEAL, p), _take(K.NUMBER, C.ORANGE, p)])
	_ok(GameAction.play(0, se))
	assert_eq(s.current, 1, "finished player does not keep the turn")


# --- views, serialization -----------------------------------------------------

func test_view_hides_opponent_cards() -> void:
	_setup(3)
	_top(_take(K.NUMBER, C.RED, 3))
	_give(0, [_take(K.NUMBER, C.RED, 4)])
	var secret := _take(K.NUMBER, C.BLUE, 7)
	_give(1, [secret])
	var v := s.make_view(0)
	assert_true(v["seats"][0].has("hand"), "own hand visible")
	assert_false(v["seats"][1].has("hand"), "opponent hand hidden")
	assert_eq(v["seats"][1]["hand_count"], 1)
	assert_eq(v["seats"][1]["backs"][0], s.cards[secret].dark.to_dict(), "only the back side is visible")
	var json := JSON.stringify(v)
	assert_false(json.contains("\"id\":%d" % secret), "id not leaked")


func test_event_redaction() -> void:
	_setup()
	_top(_take(K.NUMBER, C.RED, 3))
	_give(0, [_take(K.NUMBER, C.BLUE, 7)])
	s.draw_pile.append(_take(K.NUMBER, C.GREEN, 8))
	var events := _ok(GameAction.draw(0))
	for ev in events:
		if ev["type"] == GameEvent.CARD_DRAWN:
			assert_eq(GameEvent.redact_for(ev, 1)["card_id"], -1, "hidden from others")
			assert_true(GameEvent.redact_for(ev, 0)["card_id"] >= 0, "visible to owner")


func test_serialization_round_trip() -> void:
	var eng := RulesEngine.new()
	eng.new_match(["a", "b", "c", "d"], 555)
	var d1 := eng.state.to_dict()
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(d1)))
	assert_eq(JSON.stringify(restored.to_dict()), JSON.stringify(d1), "identical after round trip")
	# Restored engine keeps playing identically (same RNG stream).
	var eng2 := RulesEngine.new()
	eng2.load_state(restored, eng.rules)
	var a1: Array[Dictionary] = eng.legal_actions(eng.state.current)
	var a2: Array[Dictionary] = eng2.legal_actions(eng2.state.current)
	assert_eq(a1.size(), a2.size(), "same legal actions")


func test_names_are_sanitized() -> void:
	var spoof := "Ali" + String.chr(0x202E) + String.chr(0x200B) + "\n"
	assert_eq(Protocol.clean_name(spoof, 20), "Ali", "invisible/control characters removed")
	assert_eq(Protocol.clean_name("x".repeat(50), 20).length(), 20, "length capped")
