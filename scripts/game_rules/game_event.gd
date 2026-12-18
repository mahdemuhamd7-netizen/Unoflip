class_name GameEvent
extends RefCounted
## Events emitted by the rules engine, in order. The UI turns them into
## animations and sounds; the server forwards them (redacted) to clients.

const ROUND_STARTED := "round_started"       # {round, dealer, side}
const CARD_DEALT := "card_dealt"             # {player, card_id}
const STARTING_CARD := "starting_card"       # {card_id, face}
const STARTING_CARD_RETURNED := "starting_card_returned" # {card_id}
const CARD_PLAYED := "card_played"           # {player, card_id, face, color}
const CARD_DRAWN := "card_drawn"             # {player, card_id, reason}
const DECK_RESHUFFLED := "deck_reshuffled"   # {draw_count}
const COLOR_CHOSEN := "color_chosen"         # {player, color}
const AWAITING_COLOR := "awaiting_color"     # {player}
const DIRECTION_CHANGED := "direction_changed" # {direction}
const PLAYER_SKIPPED := "player_skipped"     # {player}
const EVERYONE_SKIPPED := "everyone_skipped" # {player}
const FLIPPED := "flipped"                   # {player, side, top_card_id}
const TURN_CHANGED := "turn_changed"         # {player}
const DRAWN_CARD_PLAYABLE := "drawn_card_playable" # {player, card_id}
const LAST_CARD_CALLED := "last_card_called" # {player}
const LAST_CARD_VULNERABLE := "last_card_vulnerable" # {player}
const CAUGHT := "caught"                     # {player, target, penalty}
const ROUND_OVER := "round_over"             # {winner, points, scores}
const PLAYER_FINISHED := "player_finished"   # {player, place} (1 = first)
const GAME_OVER := "game_over"               # {winner, scores}

## Draw reasons (CARD_DRAWN.reason).
const REASON_TURN := "turn"
const REASON_PENALTY := "penalty"
const REASON_CAUGHT := "caught"


## Returns a copy of the event safe to send to `viewer`: ids of cards entering
## someone else's hand are hidden. The "back" face recorded at emit time is
## kept, because in a double-sided game everyone sees the other side of
## opponents' cards.
static func redact_for(event: Dictionary, viewer: int) -> Dictionary:
	var e := event.duplicate(true)
	var t: String = e.get("type", "")
	if (t == CARD_DRAWN or t == CARD_DEALT) and int(e.get("player", -1)) != viewer:
		e["card_id"] = -1
	if t == DRAWN_CARD_PLAYABLE and int(e.get("player", -1)) != viewer:
		e["card_id"] = -1
	return e
