class_name CardFace
extends RefCounted
## One printed side of a physical card.

var color: int = CardDefs.CardColor.WILD
var kind: int = CardDefs.Kind.WILD
var number: int = -1


func _init(p_color: int = CardDefs.CardColor.WILD, p_kind: int = CardDefs.Kind.WILD, p_number: int = -1) -> void:
	color = p_color
	kind = p_kind
	number = p_number


func is_wild() -> bool:
	return CardDefs.is_wild_kind(kind)


func points() -> int:
	return CardDefs.points(kind, number)


func equals(other: CardFace) -> bool:
	return other != null and color == other.color and kind == other.kind and number == other.number


func to_dict() -> Dictionary:
	return {"c": color, "k": kind, "n": number}


static func from_dict(d: Dictionary) -> CardFace:
	return CardFace.new(int(d["c"]), int(d["k"]), int(d["n"]))


func describe() -> String:
	var c: String = CardDefs.CardColor.keys()[color]
	if kind == CardDefs.Kind.NUMBER:
		return "%s %d" % [c, number]
	return "%s %s" % [c, CardDefs.Kind.keys()[kind]]
