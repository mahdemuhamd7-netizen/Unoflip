class_name AutoPlayer
extends RefCounted
## Plays for a seat when its human has run out of turn time or has left the
## match for good. It only reads the seat's own view-level information
## (its hand, the top card, the active color), never other hands.
## The phase-5 AI replaces this for single-player difficulty levels.


static func choose(engine: RulesEngine, seat: int) -> Dictionary:
	var s := engine.state
	var legal := engine.legal_actions(seat)
	if legal.is_empty():
		return {}
	# Always protect itself with the "last card" call first.
	for a in legal:
		if a["type"] == GameAction.CALL_LAST_CARD:
			return a
	var best_color := _best_color(engine, seat)
	var best: Dictionary = {}
	var best_score := -INF
	for a in legal:
		var score := -INF
		match a["type"]:
			GameAction.CHOOSE_COLOR:
				score = 100.0 if int(a["color"]) == best_color else 0.0
			GameAction.PLAY:
				var f := s.face_of(int(a["card_id"]))
				if f.is_wild():
					# Keep wilds for later; pick our strongest color.
					score = 10.0 + (5.0 if int(a["color"]) == best_color else 0.0)
				else:
					# Dump high-value cards first.
					score = 20.0 + f.points()
			GameAction.DRAW:
				score = 1.0
			GameAction.PASS:
				score = 0.5
			GameAction.CATCH:
				score = 1000.0
		if score > best_score:
			best_score = score
			best = a
	return best


static func _best_color(engine: RulesEngine, seat: int) -> int:
	var s := engine.state
	var counts := {}
	for c in CardDefs.colors_for_side(s.side):
		counts[c] = 0
	for id in s.hand_of(seat):
		var f := s.face_of(id)
		if counts.has(f.color):
			counts[f.color] += 1
	var best: int = CardDefs.colors_for_side(s.side)[0]
	for c in counts:
		if counts[c] > counts[best]:
			best = c
	return best
