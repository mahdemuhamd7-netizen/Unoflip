class_name PlayerState
extends RefCounted
## Per-seat data inside a match. Holds card ids, never card objects.

var player_id: String = ""
var display_name: String = ""
var hand: Array[int] = []
var called_last_card: bool = false
var score: int = 0
var is_ai: bool = false
var ai_level: int = 0
var connected: bool = true


func _init(p_id: String = "", p_name: String = "") -> void:
	player_id = p_id
	display_name = p_name


func to_dict() -> Dictionary:
	return {
		"player_id": player_id,
		"display_name": display_name,
		"hand": hand.duplicate(),
		"called_last_card": called_last_card,
		"score": score,
		"is_ai": is_ai,
		"ai_level": ai_level,
		"connected": connected,
	}


static func from_dict(d: Dictionary) -> PlayerState:
	var p := PlayerState.new(str(d["player_id"]), str(d["display_name"]))
	for id in d["hand"]:
		p.hand.append(int(id))
	p.called_last_card = bool(d["called_last_card"])
	p.score = int(d["score"])
	p.is_ai = bool(d["is_ai"])
	p.ai_level = int(d["ai_level"])
	p.connected = bool(d.get("connected", true))
	return p
