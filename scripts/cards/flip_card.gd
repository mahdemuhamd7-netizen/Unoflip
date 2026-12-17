class_name FlipCard
extends RefCounted
## A physical double-sided card. Identified by a stable id (0..111) used
## everywhere in game state, network messages and animation events.

var id: int = -1
var light: CardFace
var dark: CardFace


func _init(p_id: int = -1, p_light: CardFace = null, p_dark: CardFace = null) -> void:
	id = p_id
	light = p_light
	dark = p_dark


func face(side: int) -> CardFace:
	return light if side == CardDefs.Side.LIGHT else dark


func to_dict() -> Dictionary:
	return {"id": id, "l": light.to_dict(), "d": dark.to_dict()}


static func from_dict(d: Dictionary) -> FlipCard:
	return FlipCard.new(int(d["id"]), CardFace.from_dict(d["l"]), CardFace.from_dict(d["d"]))
