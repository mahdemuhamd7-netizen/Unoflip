class_name DeckFactory
extends RefCounted
## Builds the 112-card double-sided deck.
##
## Light side: Red/Yellow/Green/Blue, numbers 1-9 (x2), Draw One, Reverse,
## Skip, Flip (x2 each per color), Wild x4, Wild Draw Two x4.
## Dark side: Pink/Teal/Orange/Purple, numbers 1-9 (x2), Draw Five, Reverse,
## Skip Everyone, Flip (x2 each per color), Wild x4, Wild Draw Color x4.
## Which dark face is printed on the back of which light face is decided by
## the seeded RNG, so every match has its own pairing.

const K := CardDefs.Kind


static func build_light_faces() -> Array[CardFace]:
	return _build_side(CardDefs.LIGHT_COLORS, [K.DRAW_ONE, K.REVERSE, K.SKIP, K.FLIP], K.WILD_DRAW_TWO)


static func build_dark_faces() -> Array[CardFace]:
	return _build_side(CardDefs.DARK_COLORS, [K.DRAW_FIVE, K.REVERSE, K.SKIP_EVERYONE, K.FLIP], K.WILD_DRAW_COLOR)


static func build_deck(rng: RandomNumberGenerator) -> Array[FlipCard]:
	var light := build_light_faces()
	var dark := build_dark_faces()
	RngUtils.shuffle(dark, rng)
	var deck: Array[FlipCard] = []
	for i in light.size():
		deck.append(FlipCard.new(i, light[i], dark[i]))
	return deck


static func _build_side(colors: Array[int], actions: Array, wild_draw_kind: int) -> Array[CardFace]:
	var faces: Array[CardFace] = []
	for color in colors:
		for n in range(CardDefs.MIN_NUMBER, CardDefs.MAX_NUMBER + 1):
			faces.append(CardFace.new(color, K.NUMBER, n))
			faces.append(CardFace.new(color, K.NUMBER, n))
		for action in actions:
			faces.append(CardFace.new(color, action))
			faces.append(CardFace.new(color, action))
	for i in 4:
		faces.append(CardFace.new(CardDefs.CardColor.WILD, K.WILD))
	for i in 4:
		faces.append(CardFace.new(CardDefs.CardColor.WILD, wild_draw_kind))
	return faces
