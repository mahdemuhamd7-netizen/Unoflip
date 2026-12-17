extends TestCase

const K := CardDefs.Kind
const C := CardDefs.CardColor


func _count(faces: Array[CardFace], kind: int, color: int = -2) -> int:
	var n := 0
	for f in faces:
		if f.kind == kind and (color == -2 or f.color == color):
			n += 1
	return n


func test_light_side_composition() -> void:
	var faces := DeckFactory.build_light_faces()
	assert_eq(faces.size(), 112, "light size")
	assert_eq(_count(faces, K.NUMBER), 72, "numbers")
	for k in [K.DRAW_ONE, K.REVERSE, K.SKIP, K.FLIP]:
		assert_eq(_count(faces, k), 8, "light action %d" % k)
		for c in CardDefs.LIGHT_COLORS:
			assert_eq(_count(faces, k, c), 2, "2 per color")
	assert_eq(_count(faces, K.WILD), 4, "wild")
	assert_eq(_count(faces, K.WILD_DRAW_TWO), 4, "wd2")
	for f in faces:
		if f.kind == K.NUMBER:
			assert_true(f.number >= 1 and f.number <= 9, "no zero cards")
		if not f.is_wild():
			assert_true(CardDefs.LIGHT_COLORS.has(f.color), "light colors only")


func test_dark_side_composition() -> void:
	var faces := DeckFactory.build_dark_faces()
	assert_eq(faces.size(), 112, "dark size")
	assert_eq(_count(faces, K.NUMBER), 72, "numbers")
	for k in [K.DRAW_FIVE, K.REVERSE, K.SKIP_EVERYONE, K.FLIP]:
		assert_eq(_count(faces, k), 8, "dark action %d" % k)
	assert_eq(_count(faces, K.WILD), 4, "wild")
	assert_eq(_count(faces, K.WILD_DRAW_COLOR), 4, "wdc")
	for f in faces:
		if not f.is_wild():
			assert_true(CardDefs.DARK_COLORS.has(f.color), "dark colors only")


func test_deck_pairs_every_face_once() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var deck := DeckFactory.build_deck(rng)
	assert_eq(deck.size(), CardDefs.DECK_SIZE, "deck size")
	var dark_counts := {}
	for i in deck.size():
		assert_eq(deck[i].id, i, "ids are indices")
		var key := deck[i].dark.describe()
		dark_counts[key] = dark_counts.get(key, 0) + 1
	assert_eq(dark_counts.get("PINK 5", 0), 2, "dark faces preserved")
	assert_eq(dark_counts.get("WILD WILD_DRAW_COLOR", 0), 4, "wdc preserved")


func test_deck_is_deterministic_per_seed() -> void:
	var a := RandomNumberGenerator.new()
	a.seed = 7
	var b := RandomNumberGenerator.new()
	b.seed = 7
	var da := DeckFactory.build_deck(a)
	var db := DeckFactory.build_deck(b)
	for i in da.size():
		assert_true(da[i].dark.equals(db[i].dark), "same pairing for same seed")


func test_points_table() -> void:
	assert_eq(CardDefs.points(K.NUMBER, 7), 7)
	assert_eq(CardDefs.points(K.DRAW_ONE, -1), 10)
	assert_eq(CardDefs.points(K.FLIP, -1), 20)
	assert_eq(CardDefs.points(K.DRAW_FIVE, -1), 20)
	assert_eq(CardDefs.points(K.SKIP_EVERYONE, -1), 30)
	assert_eq(CardDefs.points(K.WILD, -1), 40)
	assert_eq(CardDefs.points(K.WILD_DRAW_TWO, -1), 50)
	assert_eq(CardDefs.points(K.WILD_DRAW_COLOR, -1), 60)
