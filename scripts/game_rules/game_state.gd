class_name GameState
extends RefCounted
## Complete, authoritative match state. Pure data: no nodes, no UI, no network.
## The same class is used by single-player, local and server-hosted matches.

enum Phase {
	NOT_STARTED,
	AWAITING_PLAY,           # current player must play or draw
	AWAITING_DRAWN_DECISION, # current player drew a playable card: play it or pass
	AWAITING_COLOR,          # color_chooser must pick a color
	ROUND_OVER,
	GAME_OVER,
}

const NO_PLAYER := -1
const NO_CARD := -1

var cards: Array[FlipCard] = []    # indexed by card id, fixed for the match
var players: Array[PlayerState] = []
var draw_pile: Array[int] = []     # last element = top
var discard_pile: Array[int] = []  # last element = top
var side: int = CardDefs.Side.LIGHT
var direction: int = 1
var current: int = 0
var dealer: int = NO_PLAYER
var phase: int = Phase.NOT_STARTED
var active_color: int = CardDefs.CardColor.WILD
var color_chooser: int = NO_PLAYER
var pending_advance: int = 0       # turn steps applied after a color is chosen
var drawn_card_id: int = NO_CARD
var vulnerable_player: int = NO_PLAYER # has one card, did not call, can be caught
var round_number: int = 0
var winner: int = NO_PLAYER
## Finishing order this round: places[0] is 1st place. Finished players are
## out of the turn order.
var places: Array[int] = []
var match_seed: int = 0
var rng := RandomNumberGenerator.new()


func player_count() -> int:
	return players.size()


func card(id: int) -> FlipCard:
	return cards[id]


func face_of(id: int) -> CardFace:
	return cards[id].face(side)


func back_of(id: int) -> CardFace:
	return cards[id].face(CardDefs.other_side(side))


func top_card_id() -> int:
	return discard_pile.back() if not discard_pile.is_empty() else NO_CARD


func top_face() -> CardFace:
	var id := top_card_id()
	return face_of(id) if id != NO_CARD else null


func next_index(from: int, steps: int = 1) -> int:
	var n := players.size()
	if places.is_empty():
		return posmod(from + direction * steps, n)
	# Finished players are skipped.
	var i := from
	for s in steps:
		for k in n:
			i = posmod(i + direction, n)
			if not places.has(i):
				break
	return i


func is_finished(player: int) -> bool:
	return places.has(player)


func active_count() -> int:
	return players.size() - places.size()


func hand_of(player: int) -> Array[int]:
	return players[player].hand


## Every card id must be in exactly one place. Used by tests and the server.
func check_integrity() -> String:
	var seen := {}
	var all: Array[int] = []
	all.append_array(draw_pile)
	all.append_array(discard_pile)
	for p in players:
		all.append_array(p.hand)
	for id in all:
		if seen.has(id):
			return "duplicate card %d" % id
		seen[id] = true
	if all.size() != cards.size():
		return "card count %d != %d" % [all.size(), cards.size()]
	return ""


# --- Serialization (server persistence, reconnection, save games) ---------

func to_dict() -> Dictionary:
	var card_list := []
	for c in cards:
		card_list.append(c.to_dict())
	var player_list := []
	for p in players:
		player_list.append(p.to_dict())
	return {
		"cards": card_list,
		"players": player_list,
		"draw_pile": draw_pile.duplicate(),
		"discard_pile": discard_pile.duplicate(),
		"side": side,
		"direction": direction,
		"current": current,
		"dealer": dealer,
		"phase": phase,
		"active_color": active_color,
		"color_chooser": color_chooser,
		"pending_advance": pending_advance,
		"drawn_card_id": drawn_card_id,
		"vulnerable_player": vulnerable_player,
		"round_number": round_number,
		"winner": winner,
		"places": places.duplicate(),
		"seed": str(match_seed), # strings: JSON numbers lose 64-bit precision
		"rng_state": str(rng.state),
	}


static func from_dict(d: Dictionary) -> GameState:
	var s := GameState.new()
	for c in d["cards"]:
		s.cards.append(FlipCard.from_dict(c))
	for p in d["players"]:
		s.players.append(PlayerState.from_dict(p))
	for id in d["draw_pile"]:
		s.draw_pile.append(int(id))
	for id in d["discard_pile"]:
		s.discard_pile.append(int(id))
	s.side = int(d["side"])
	s.direction = int(d["direction"])
	s.current = int(d["current"])
	s.dealer = int(d["dealer"])
	s.phase = int(d["phase"])
	s.active_color = int(d["active_color"])
	s.color_chooser = int(d["color_chooser"])
	s.pending_advance = int(d["pending_advance"])
	s.drawn_card_id = int(d["drawn_card_id"])
	s.vulnerable_player = int(d["vulnerable_player"])
	s.round_number = int(d["round_number"])
	s.winner = int(d["winner"])
	for x in d.get("places", []):
		s.places.append(int(x))
	s.match_seed = str(d["seed"]).to_int()
	s.rng.seed = s.match_seed
	s.rng.state = str(d["rng_state"]).to_int()
	return s


# --- Per-player view (what a client or an AI is allowed to know) ----------

func make_view(viewer: int) -> Dictionary:
	var top := top_card_id()
	var seats := []
	for i in players.size():
		var p := players[i]
		var seat := {
			"name": p.display_name,
			"hand_count": p.hand.size(),
			"score": p.score,
			"called_last_card": p.called_last_card,
			"is_ai": p.is_ai,
			"connected": p.connected,
		}
		if i == viewer:
			var own := []
			for id in p.hand:
				own.append({"id": id, "face": face_of(id).to_dict(), "back": back_of(id).to_dict()})
			seat["hand"] = own
		else:
			# Opponents' cards are seen from behind, which is their other side.
			var backs := []
			for id in p.hand:
				backs.append(back_of(id).to_dict())
			seat["backs"] = backs
		seats.append(seat)
	var draw_top_back := {}
	if not draw_pile.is_empty():
		draw_top_back = back_of(draw_pile.back()).to_dict()
	return {
		"viewer": viewer,
		"side": side,
		"direction": direction,
		"current": current,
		"dealer": dealer,
		"phase": phase,
		"active_color": active_color,
		"color_chooser": color_chooser,
		"drawn_card_id": drawn_card_id if viewer == current else NO_CARD,
		"vulnerable_player": vulnerable_player,
		"round_number": round_number,
		"winner": winner,
		"places": places.duplicate(),
		"top_card_id": top,
		"top_face": face_of(top).to_dict() if top != NO_CARD else {},
		"discard_count": discard_pile.size(),
		"draw_count": draw_pile.size(),
		"draw_top_back": draw_top_back,
		"seats": seats,
	}
