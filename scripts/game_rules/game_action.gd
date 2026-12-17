class_name GameAction
extends RefCounted
## Commands sent to RulesEngine.apply(). Plain Dictionaries so they can travel
## over the network unchanged and be validated on the server.

const PLAY := "play"                 # {player, card_id, color?}
const DRAW := "draw"                 # {player}
const PASS := "pass"                 # {player} keep the card just drawn
const CHOOSE_COLOR := "choose_color" # {player, color}
const CALL_LAST_CARD := "call_last_card" # {player}
const CATCH := "catch"               # {player, target}
const NEXT_ROUND := "next_round"     # {}


static func play(player: int, card_id: int, color: int = CardDefs.CardColor.WILD) -> Dictionary:
	return {"type": PLAY, "player": player, "card_id": card_id, "color": color}


static func draw(player: int) -> Dictionary:
	return {"type": DRAW, "player": player}


static func pass_turn(player: int) -> Dictionary:
	return {"type": PASS, "player": player}


static func choose_color(player: int, color: int) -> Dictionary:
	return {"type": CHOOSE_COLOR, "player": player, "color": color}


static func call_last_card(player: int) -> Dictionary:
	return {"type": CALL_LAST_CARD, "player": player}


static func catch_player(player: int, target: int) -> Dictionary:
	return {"type": CATCH, "player": player, "target": target}


static func next_round() -> Dictionary:
	return {"type": NEXT_ROUND}
