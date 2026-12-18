class_name AiPlayer
extends RefCounted
## Computer opponent with four levels. It only uses what a player at the
## table can know: its own hand, the discard pile, the active color, how many
## cards everyone holds, and the *backs* of opponents' cards (on a
## double-sided deck the back of a card is its other face, visible to all).
## It never looks at the faces of other players' hands or the draw pile.

enum Level { EASY, NORMAL, HARD, EXPERT }

const K := CardDefs.Kind
const LEVEL_KEYS := ["AI_EASY", "AI_NORMAL", "AI_HARD", "AI_EXPERT"]


static func choose(engine: RulesEngine, seat: int, level: int, rng: RandomNumberGenerator) -> Dictionary:
	var legal := engine.legal_actions(seat)
	if legal.is_empty():
		return {}
	var main: Array[Dictionary] = []
	for a in legal:
		match a["type"]:
			GameAction.CALL_LAST_CARD:
				# Easy players sometimes forget to call.
				if level > Level.EASY or rng.randf() < 0.6:
					return a
			GameAction.CATCH:
				pass # catching is decided separately (see catch_chance)
			_:
				main.append(a)
	if main.is_empty():
		return {}
	if level == Level.EASY:
		return _easy(engine, seat, main, rng)
	var best: Dictionary = main[0]
	var best_score := -INF
	for a in main:
		var sc := _score(engine, seat, a, level) + rng.randf() * (6.0 if level == Level.NORMAL else 1.0)
		if sc > best_score:
			best_score = sc
			best = a
	return best


## Probability per check that this bot notices a player who forgot to call.
static func catch_chance(level: int) -> float:
	return [0.25, 0.6, 0.9, 1.0][clampi(level, 0, 3)]


# ---------------------------------------------------------------------------

static func _easy(engine: RulesEngine, seat: int, main: Array[Dictionary], rng: RandomNumberGenerator) -> Dictionary:
	var plays := main.filter(func(a: Dictionary) -> bool: return a["type"] == GameAction.PLAY)
	if not plays.is_empty() and rng.randf() < 0.9:
		return plays[rng.randi_range(0, plays.size() - 1)]
	for t in [GameAction.CHOOSE_COLOR, GameAction.DRAW, GameAction.PASS]:
		var opts := main.filter(func(a: Dictionary) -> bool: return a["type"] == t)
		if not opts.is_empty():
			return opts[rng.randi_range(0, opts.size() - 1)]
	return main[0]


static func _score(engine: RulesEngine, seat: int, a: Dictionary, level: int) -> float:
	var s := engine.state
	var n := s.player_count()
	var next := s.next_index(seat)
	var next_cards := s.hand_of(next).size()
	var my_cards := s.hand_of(seat).size()
	var danger := _min_opponent_cards(s, seat) # someone close to winning?
	match a["type"]:
		GameAction.CHOOSE_COLOR:
			return _color_value(engine, seat, int(a["color"]), level)
		GameAction.DRAW:
			return 1.0
		GameAction.PASS:
			return 0.5
		GameAction.PLAY:
			var f := s.face_of(int(a["card_id"]))
			var sc := 20.0 + f.points() * 0.35 # dump heavy cards
			if f.is_wild():
				# Keep wilds for emergencies unless the game is getting tight.
				sc = 8.0 + (30.0 if danger <= 2 or my_cards <= 2 else 0.0)
				sc += _color_value(engine, seat, int(a["color"]), level) * 0.5
				if CardDefs.is_restricted_wild(f.kind):
					sc += 12.0 if next_cards <= 3 else 4.0
			else:
				# Keep the color we hold most of: playing it keeps options open.
				sc += _count_color(s, seat, f.color) * 1.5
			if level >= Level.HARD:
				match f.kind:
					K.DRAW_ONE, K.DRAW_FIVE, K.WILD_DRAW_TWO, K.WILD_DRAW_COLOR, K.SKIP:
						# Hit the next player when they are close to winning.
						sc += 25.0 if next_cards <= 2 else (10.0 if next_cards <= 4 else 0.0)
					K.SKIP_EVERYONE:
						sc += 18.0 if danger <= 3 else 6.0
					K.REVERSE:
						var prev := s.next_index(seat, -1) if n > 2 else next
						sc += 12.0 if next_cards < s.hand_of(prev).size() else 0.0
					K.FLIP:
						sc += _flip_value(engine, seat, level)
			return sc
	return 0.0


## Is turning the deck over good for us? Compares our hand on the other side
## with what the opponents will hold (their visible backs).
static func _flip_value(engine: RulesEngine, seat: int, level: int) -> float:
	var s := engine.state
	var other := CardDefs.other_side(s.side)
	var mine_now := 0.0
	var mine_other := 0.0
	for id in s.hand_of(seat):
		mine_now += s.face_of(id).points()
		mine_other += s.card(id).face(other).points()
	var v := (mine_now - mine_other) * 0.15 # flipping into lighter cards is good
	if level >= Level.EXPERT:
		# Opponents' backs become their faces: are they weaker over there?
		for p in s.player_count():
			if p == seat:
				continue
			var wild_other := 0
			for id in s.hand_of(p):
				var bf := s.back_of(id)
				if bf.is_wild():
					wild_other += 1
			v -= wild_other * 3.0
			if s.hand_of(p).size() <= 2:
				v += 8.0 # disrupt a player about to win
	return v


static func _color_value(engine: RulesEngine, seat: int, color: int, level: int) -> float:
	var s := engine.state
	var v := _count_color(s, seat, color) * 10.0
	if level >= Level.EXPERT:
		# Prefer colors the next player shows few of on their backs after a
		# flip, and avoid colors the board says they just played.
		var next := s.next_index(seat)
		var top := s.top_face()
		if top != null and top.color == color:
			v += 2.0
		v -= _visible_hint(s, next, color)
	return v


static func _visible_hint(s: GameState, player: int, _color: int) -> float:
	# A player holding many cards is more likely to hold any given color.
	return s.hand_of(player).size() * 0.3


static func _count_color(s: GameState, seat: int, color: int) -> int:
	var c := 0
	for id in s.hand_of(seat):
		if s.face_of(id).color == color:
			c += 1
	return c


static func _min_opponent_cards(s: GameState, seat: int) -> int:
	var m := 999
	for p in s.player_count():
		if p != seat:
			m = mini(m, s.hand_of(p).size())
	return m
