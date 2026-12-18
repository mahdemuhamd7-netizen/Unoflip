class_name RulesEngine
extends RefCounted
## Authoritative rules for the double-sided shedding game.
##
## Usage:
##   var engine := RulesEngine.new()
##   var events := engine.new_match(["You", "Bot 1", "Bot 2"], seed)
##   var result := engine.apply(GameAction.play(0, card_id))
##   if result.ok: animate(result.events)
##
## apply() validates every action before changing anything, so an illegal
## action never mutates the state. The engine has no dependency on nodes,
## the scene tree, UI or networking: it runs identically on clients, on the
## headless server and in tests.

const C := CardDefs.CardColor
const K := CardDefs.Kind
const P := GameState.Phase

# Error codes (also translation keys).
const ERR_UNKNOWN_ACTION := "ERR_UNKNOWN_ACTION"
const ERR_BAD_PLAYER := "ERR_BAD_PLAYER"
const ERR_WRONG_PHASE := "ERR_WRONG_PHASE"
const ERR_NOT_YOUR_TURN := "ERR_NOT_YOUR_TURN"
const ERR_CARD_NOT_IN_HAND := "ERR_CARD_NOT_IN_HAND"
const ERR_ILLEGAL_CARD := "ERR_ILLEGAL_CARD"
const ERR_ONLY_DRAWN_CARD := "ERR_ONLY_DRAWN_CARD"
const ERR_COLOR_REQUIRED := "ERR_COLOR_REQUIRED"
const ERR_MUST_PLAY := "ERR_MUST_PLAY"
const ERR_CANNOT_CALL := "ERR_CANNOT_CALL"
const ERR_CANNOT_CATCH := "ERR_CANNOT_CATCH"

var state: GameState
var rules: RuleSet
var _events: Array[Dictionary] = []


# ===========================================================================
# Match lifecycle
# ===========================================================================

func new_match(player_names: Array, match_seed: int, p_rules: RuleSet = null) -> Array[Dictionary]:
	rules = p_rules if p_rules != null else RuleSet.new()
	assert(player_names.size() >= rules.min_players and player_names.size() <= rules.max_players)
	state = GameState.new()
	state.match_seed = match_seed
	state.rng.seed = match_seed
	state.cards = DeckFactory.build_deck(state.rng)
	for i in player_names.size():
		state.players.append(PlayerState.new("p%d" % i, str(player_names[i])))
	# First round: the last seat deals so seat 0 (the local player) starts.
	state.dealer = player_names.size() - 1
	_events = []
	_start_round(false)
	return _events.duplicate()


## Restores an engine around an existing state (reconnect, server restart).
func load_state(p_state: GameState, p_rules: RuleSet) -> void:
	state = p_state
	rules = p_rules


func apply(action: Dictionary) -> Dictionary:
	_events = []
	var err := _dispatch(action)
	if err != "":
		_events = []
		return {"ok": false, "error": err, "events": []}
	return {"ok": true, "error": "", "events": _events.duplicate()}


func _dispatch(a: Dictionary) -> String:
	var t: String = a.get("type", "")
	if t == GameAction.NEXT_ROUND:
		return _next_round()
	var p: int = int(a.get("player", -1))
	if p < 0 or p >= state.player_count():
		return ERR_BAD_PLAYER
	match t:
		GameAction.PLAY:
			return _play(p, int(a.get("card_id", -1)), int(a.get("color", C.WILD)))
		GameAction.DRAW:
			return _draw_action(p)
		GameAction.PASS:
			return _pass(p)
		GameAction.CHOOSE_COLOR:
			return _choose_color(p, int(a.get("color", C.WILD)))
		GameAction.CALL_LAST_CARD:
			return _call_last_card(p)
		GameAction.CATCH:
			return _catch(p, int(a.get("target", -1)))
	return ERR_UNKNOWN_ACTION


# ===========================================================================
# Queries (used by UI highlighting, AI and server validation)
# ===========================================================================

func is_legal_play(player: int, card_id: int) -> bool:
	var f := state.face_of(card_id)
	if f.is_wild():
		if CardDefs.is_restricted_wild(f.kind) and rules.enforce_wild_draw_restriction:
			return not _holds_color(player, state.active_color)
		return true
	if f.color == state.active_color:
		return true
	var top := state.top_face()
	if top == null or top.is_wild():
		return false
	if top.kind == K.NUMBER:
		return f.kind == K.NUMBER and f.number == top.number
	return f.kind == top.kind


func playable_cards(player: int) -> Array[int]:
	var out: Array[int] = []
	for id in state.hand_of(player):
		if is_legal_play(player, id):
			out.append(id)
	return out


func has_playable(player: int) -> bool:
	for id in state.hand_of(player):
		if is_legal_play(player, id):
			return true
	return false


func can_call_last_card(player: int) -> bool:
	var ps := state.players[player]
	if ps.called_last_card or state.phase == P.ROUND_OVER or state.phase == P.GAME_OVER:
		return false
	var n := ps.hand.size()
	if n == 1:
		return state.vulnerable_player == player
	return n == 2 and player == state.current and has_playable(player)


func can_catch(player: int, target: int) -> bool:
	return target != player and target == state.vulnerable_player \
		and target >= 0 and state.players[target].hand.size() == 1 \
		and not state.players[target].called_last_card


## Every action the player may legally send right now.
func legal_actions(player: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	match state.phase:
		P.AWAITING_PLAY:
			if player == state.current:
				for id in playable_cards(player):
					_append_play_options(out, player, id)
				if rules.allow_draw_with_playable or not has_playable(player):
					out.append(GameAction.draw(player))
		P.AWAITING_DRAWN_DECISION:
			if player == state.current:
				if is_legal_play(player, state.drawn_card_id):
					_append_play_options(out, player, state.drawn_card_id)
				out.append(GameAction.pass_turn(player))
		P.AWAITING_COLOR:
			if player == state.color_chooser:
				for c in CardDefs.colors_for_side(state.side):
					out.append(GameAction.choose_color(player, c))
	if can_call_last_card(player):
		out.append(GameAction.call_last_card(player))
	if state.vulnerable_player != GameState.NO_PLAYER and can_catch(player, state.vulnerable_player):
		out.append(GameAction.catch_player(player, state.vulnerable_player))
	return out


func _append_play_options(out: Array[Dictionary], player: int, id: int) -> void:
	if state.face_of(id).is_wild():
		for c in CardDefs.colors_for_side(state.side):
			out.append(GameAction.play(player, id, c))
	else:
		out.append(GameAction.play(player, id))


func _holds_color(player: int, color: int) -> bool:
	for id in state.hand_of(player):
		if state.face_of(id).color == color:
			return true
	return false


# ===========================================================================
# Actions
# ===========================================================================

func _play(p: int, card_id: int, chosen_color: int) -> String:
	var from_drawn := state.phase == P.AWAITING_DRAWN_DECISION
	if state.phase != P.AWAITING_PLAY and not from_drawn:
		return ERR_WRONG_PHASE
	if p != state.current:
		return ERR_NOT_YOUR_TURN
	if not state.hand_of(p).has(card_id):
		return ERR_CARD_NOT_IN_HAND
	if from_drawn and card_id != state.drawn_card_id:
		return ERR_ONLY_DRAWN_CARD
	if not is_legal_play(p, card_id):
		return ERR_ILLEGAL_CARD
	var face := state.face_of(card_id)
	if face.is_wild() and not CardDefs.colors_for_side(state.side).has(chosen_color):
		return ERR_COLOR_REQUIRED

	# --- validated: mutate from here on ---
	_on_player_acted(p)
	state.hand_of(p).erase(card_id)
	state.discard_pile.append(card_id)
	state.drawn_card_id = GameState.NO_CARD
	state.active_color = chosen_color if face.is_wild() else face.color
	_emit(GameEvent.CARD_PLAYED, {"player": p, "card_id": card_id, "face": face.to_dict(), "color": state.active_color})

	var hand_left := state.hand_of(p).size()
	if hand_left == 1 and not state.players[p].called_last_card:
		state.vulnerable_player = p
		_emit(GameEvent.LAST_CARD_VULNERABLE, {"player": p})

	if hand_left == 0:
		if rules.play_for_places and state.active_count() > 2:
			# Takes a place; the card still works and the rest play on.
			state.places.append(p)
			if state.winner == GameState.NO_PLAYER:
				state.winner = p
			_emit(GameEvent.PLAYER_FINISHED, {"player": p, "place": state.places.size()})
			_resolve_effect(p, face)
			return ""
		_resolve_final_card(p, face)
		_end_round(p)
		return ""
	_resolve_effect(p, face)
	return ""


func _draw_action(p: int) -> String:
	if state.phase != P.AWAITING_PLAY:
		return ERR_WRONG_PHASE
	if p != state.current:
		return ERR_NOT_YOUR_TURN
	if not rules.allow_draw_with_playable and has_playable(p):
		return ERR_MUST_PLAY

	_on_player_acted(p)
	var last := GameState.NO_CARD
	while true:
		var got := _draw_cards(p, 1, GameEvent.REASON_TURN)
		if got.is_empty():
			break
		last = got[0]
		if not rules.draw_until_playable or is_legal_play(p, last):
			break
	if last != GameState.NO_CARD and is_legal_play(p, last):
		state.drawn_card_id = last
		state.phase = P.AWAITING_DRAWN_DECISION
		_emit(GameEvent.DRAWN_CARD_PLAYABLE, {"player": p, "card_id": last})
	else:
		_advance(1)
	return ""


func _pass(p: int) -> String:
	if state.phase != P.AWAITING_DRAWN_DECISION:
		return ERR_WRONG_PHASE
	if p != state.current:
		return ERR_NOT_YOUR_TURN
	state.drawn_card_id = GameState.NO_CARD
	_advance(1)
	return ""


func _choose_color(p: int, color: int) -> String:
	if state.phase != P.AWAITING_COLOR:
		return ERR_WRONG_PHASE
	if p != state.color_chooser:
		return ERR_NOT_YOUR_TURN
	if not CardDefs.colors_for_side(state.side).has(color):
		return ERR_COLOR_REQUIRED
	state.active_color = color
	state.color_chooser = GameState.NO_PLAYER
	_emit(GameEvent.COLOR_CHOSEN, {"player": p, "color": color})
	_advance(state.pending_advance)
	return ""


func _call_last_card(p: int) -> String:
	if not can_call_last_card(p):
		return ERR_CANNOT_CALL
	state.players[p].called_last_card = true
	if state.vulnerable_player == p:
		state.vulnerable_player = GameState.NO_PLAYER
	_emit(GameEvent.LAST_CARD_CALLED, {"player": p})
	return ""


func _catch(p: int, target: int) -> String:
	if target < 0 or target >= state.player_count() or not can_catch(p, target):
		return ERR_CANNOT_CATCH
	state.vulnerable_player = GameState.NO_PLAYER
	_emit(GameEvent.CAUGHT, {"player": p, "target": target, "penalty": rules.last_card_penalty})
	_draw_cards(target, rules.last_card_penalty, GameEvent.REASON_CAUGHT)
	return ""


func _next_round() -> String:
	if state.phase != P.ROUND_OVER:
		return ERR_WRONG_PHASE
	_start_round(true)
	return ""


# ===========================================================================
# Card effects
# ===========================================================================

func _resolve_effect(p: int, face: CardFace) -> void:
	match face.kind:
		K.NUMBER, K.WILD:
			_advance(1)
		K.DRAW_ONE, K.DRAW_FIVE, K.WILD_DRAW_TWO:
			_penalize_next(CardDefs.draw_amount(face.kind))
			_advance(2)
		K.WILD_DRAW_COLOR:
			_draw_until_color(state.next_index(state.current), state.active_color)
			_skip_event(state.next_index(state.current))
			_advance(2)
		K.SKIP:
			_skip_event(state.next_index(state.current))
			_advance(2)
		K.SKIP_EVERYONE:
			_emit(GameEvent.EVERYONE_SKIPPED, {"player": p})
			_advance(0)
		K.REVERSE:
			state.direction = -state.direction
			_emit(GameEvent.DIRECTION_CHANGED, {"direction": state.direction})
			if state.active_count() == 2:
				# With two players Reverse works like Skip.
				_skip_event(state.next_index(state.current))
				_advance(2)
			else:
				_advance(1)
		K.FLIP:
			_flip(p)
			if state.top_face().is_wild():
				_request_color(p, 1)
			else:
				_advance(1)


## The last card of a round still applies its draw / flip effect; drawn cards
## count towards the winner's points.
func _resolve_final_card(p: int, face: CardFace) -> void:
	match face.kind:
		K.DRAW_ONE, K.DRAW_FIVE, K.WILD_DRAW_TWO:
			_penalize_next(CardDefs.draw_amount(face.kind))
		K.WILD_DRAW_COLOR:
			_draw_until_color(state.next_index(state.current), state.active_color)
		K.FLIP:
			_flip(p)


func _penalize_next(amount: int) -> void:
	var victim := state.next_index(state.current)
	_draw_cards(victim, amount, GameEvent.REASON_PENALTY)
	_skip_event(victim)


## Flip: the discard pile is turned over (the Flip card ends at the bottom),
## the draw pile is turned over, and every hand shows its other side.
func _flip(p: int) -> void:
	state.side = CardDefs.other_side(state.side)
	state.discard_pile.reverse()
	state.draw_pile.reverse()
	var top := state.top_face()
	state.active_color = top.color
	_emit(GameEvent.FLIPPED, {"player": p, "side": state.side, "top_card_id": state.top_card_id(), "top_face": top.to_dict()})


func _request_color(chooser: int, advance_after: int) -> void:
	state.phase = P.AWAITING_COLOR
	state.color_chooser = chooser
	state.pending_advance = advance_after
	_emit(GameEvent.AWAITING_COLOR, {"player": chooser})


func _skip_event(victim: int) -> void:
	_emit(GameEvent.PLAYER_SKIPPED, {"player": victim})


func _advance(steps: int) -> void:
	state.current = state.next_index(state.current, steps)
	if state.is_finished(state.current):
		state.current = state.next_index(state.current, 1)
	state.phase = P.AWAITING_PLAY
	_emit(GameEvent.TURN_CHANGED, {"player": state.current})


## Any play/draw by another player closes the window for catching the
## previous player who forgot to call "last card".
func _on_player_acted(p: int) -> void:
	if state.vulnerable_player != GameState.NO_PLAYER and state.vulnerable_player != p:
		state.vulnerable_player = GameState.NO_PLAYER


# ===========================================================================
# Drawing
# ===========================================================================

func _draw_cards(p: int, amount: int, reason: String) -> Array[int]:
	var got: Array[int] = []
	for i in amount:
		var id := _pop_draw_pile()
		if id == GameState.NO_CARD:
			break
		_give(p, id, reason)
		got.append(id)
	return got


func _draw_until_color(p: int, color: int) -> void:
	while true:
		var id := _pop_draw_pile()
		if id == GameState.NO_CARD:
			return
		_give(p, id, GameEvent.REASON_PENALTY)
		if state.face_of(id).color == color:
			return


func _give(p: int, id: int, reason: String) -> void:
	var ps := state.players[p]
	ps.hand.append(id)
	if ps.hand.size() > 1:
		ps.called_last_card = false
		if state.vulnerable_player == p:
			state.vulnerable_player = GameState.NO_PLAYER
	_emit(GameEvent.CARD_DRAWN, {"player": p, "card_id": id, "reason": reason, "back": state.back_of(id).to_dict()})


func _pop_draw_pile() -> int:
	if state.draw_pile.is_empty():
		_reshuffle_discard()
	if state.draw_pile.is_empty():
		return GameState.NO_CARD
	return state.draw_pile.pop_back()


func _reshuffle_discard() -> void:
	if state.discard_pile.size() <= 1:
		return
	var top: int = state.discard_pile.pop_back()
	var rest := state.discard_pile.duplicate()
	state.discard_pile.clear()
	state.discard_pile.append(top)
	RngUtils.shuffle(rest, state.rng)
	state.draw_pile.append_array(rest)
	_emit(GameEvent.DECK_RESHUFFLED, {"draw_count": state.draw_pile.size()})


# ===========================================================================
# Rounds and scoring
# ===========================================================================

func _start_round(rotate_dealer: bool) -> void:
	var n := state.player_count()
	if rotate_dealer:
		state.dealer = posmod(state.dealer + 1, n)
	state.round_number += 1
	state.side = CardDefs.Side.LIGHT
	state.direction = 1
	state.winner = GameState.NO_PLAYER
	state.places.clear()
	state.drawn_card_id = GameState.NO_CARD
	state.vulnerable_player = GameState.NO_PLAYER
	state.color_chooser = GameState.NO_PLAYER
	state.pending_advance = 0
	state.draw_pile.clear()
	state.discard_pile.clear()
	for ps in state.players:
		ps.hand.clear()
		ps.called_last_card = false
	for c in state.cards:
		state.draw_pile.append(c.id)
	RngUtils.shuffle(state.draw_pile, state.rng)
	_emit(GameEvent.ROUND_STARTED, {"round": state.round_number, "dealer": state.dealer, "side": state.side})

	# Deal one card at a time, starting left of the dealer.
	for r in rules.hand_size:
		for k in n:
			var seat := posmod(state.dealer + 1 + k, n)
			var id: int = state.draw_pile.pop_back()
			state.players[seat].hand.append(id)
			_emit(GameEvent.CARD_DEALT, {"player": seat, "card_id": id, "back": state.back_of(id).to_dict()})

	# Starting card. Wild Draw Two and Flip go back into the deck.
	var start: int = state.draw_pile.pop_back()
	while _is_bad_starting_card(start):
		_emit(GameEvent.STARTING_CARD_RETURNED, {"card_id": start})
		state.draw_pile.insert(state.rng.randi_range(0, state.draw_pile.size()), start)
		start = state.draw_pile.pop_back()
	state.discard_pile.append(start)
	var face := state.face_of(start)
	state.active_color = face.color
	_emit(GameEvent.STARTING_CARD, {"card_id": start, "face": face.to_dict()})

	state.current = state.next_index(state.dealer, 1)
	match face.kind:
		K.WILD:
			_request_color(state.current, 0)
			return
		K.DRAW_ONE:
			_draw_cards(state.current, 1, GameEvent.REASON_PENALTY)
			_skip_event(state.current)
			state.current = state.next_index(state.current, 1)
		K.SKIP:
			_skip_event(state.current)
			state.current = state.next_index(state.current, 1)
		K.REVERSE:
			state.direction = -1
			_emit(GameEvent.DIRECTION_CHANGED, {"direction": state.direction})
			state.current = state.dealer
	state.phase = P.AWAITING_PLAY
	_emit(GameEvent.TURN_CHANGED, {"player": state.current})


func _is_bad_starting_card(id: int) -> bool:
	var k := state.face_of(id).kind
	return k == K.WILD_DRAW_TWO or k == K.FLIP


func round_points(winner: int) -> int:
	var total := 0
	for i in state.player_count():
		if i == winner:
			continue
		for id in state.hand_of(i):
			total += state.face_of(id).points()
	return total


func _end_round(last_out: int) -> void:
	var winner := last_out
	if rules.play_for_places:
		# last_out takes the next place; whoever still holds cards is last.
		state.places.append(last_out)
		for i in state.player_count():
			if not state.places.has(i):
				state.places.append(i)
		winner = state.places[0]
		_emit(GameEvent.PLAYER_FINISHED, {"player": last_out, "place": state.places.size() - 1})
	var pts := round_points(winner)
	state.players[winner].score += pts
	state.winner = winner
	state.vulnerable_player = GameState.NO_PLAYER
	state.color_chooser = GameState.NO_PLAYER
	var scores := []
	for ps in state.players:
		scores.append(ps.score)
	_emit(GameEvent.ROUND_OVER, {"winner": winner, "points": pts, "scores": scores, "places": state.places.duplicate()})
	if rules.play_for_places or state.players[winner].score >= rules.target_score:
		state.phase = P.GAME_OVER
		_emit(GameEvent.GAME_OVER, {"winner": winner, "scores": scores, "places": state.places.duplicate()})
	else:
		state.phase = P.ROUND_OVER


func _emit(type: String, data: Dictionary) -> void:
	data["type"] = type
	_events.append(data)
