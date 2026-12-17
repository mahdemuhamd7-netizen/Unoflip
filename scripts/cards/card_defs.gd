class_name CardDefs
extends RefCounted
## Static definitions for the double-sided deck: sides, colors, kinds, points.

enum Side { LIGHT, DARK }

enum CardColor { WILD, RED, YELLOW, GREEN, BLUE, PINK, TEAL, ORANGE, PURPLE }

enum Kind {
	NUMBER,
	DRAW_ONE,        # light
	REVERSE,         # both sides
	SKIP,            # light
	FLIP,            # both sides
	WILD,            # both sides
	WILD_DRAW_TWO,   # light
	DRAW_FIVE,       # dark
	SKIP_EVERYONE,   # dark
	WILD_DRAW_COLOR, # dark
}

const LIGHT_COLORS: Array[int] = [CardColor.RED, CardColor.YELLOW, CardColor.GREEN, CardColor.BLUE]
const DARK_COLORS: Array[int] = [CardColor.PINK, CardColor.TEAL, CardColor.ORANGE, CardColor.PURPLE]

const DECK_SIZE := 112
const MIN_NUMBER := 1
const MAX_NUMBER := 9

## Display colors used by the card renderer and UI theme.
const COLOR_VALUES := {
	CardColor.WILD: Color("#1b1b24"),
	CardColor.RED: Color("#e8384f"),
	CardColor.YELLOW: Color("#ffc928"),
	CardColor.GREEN: Color("#2fbf71"),
	CardColor.BLUE: Color("#2f7cf6"),
	CardColor.PINK: Color("#ff4fa3"),
	CardColor.TEAL: Color("#19c6c0"),
	CardColor.ORANGE: Color("#ff8a1f"),
	CardColor.PURPLE: Color("#8a4dff"),
}


static func colors_for_side(side: int) -> Array[int]:
	return LIGHT_COLORS if side == Side.LIGHT else DARK_COLORS


static func other_side(side: int) -> int:
	return Side.DARK if side == Side.LIGHT else Side.LIGHT


static func is_wild_kind(kind: int) -> bool:
	return kind == Kind.WILD or kind == Kind.WILD_DRAW_TWO or kind == Kind.WILD_DRAW_COLOR


## Wild cards that may only be played when the player holds no card of the active color.
static func is_restricted_wild(kind: int) -> bool:
	return kind == Kind.WILD_DRAW_TWO or kind == Kind.WILD_DRAW_COLOR


## Fixed number of cards the next player draws (0 when not a draw card,
## -1 for Wild Draw Color which draws until the chosen color appears).
static func draw_amount(kind: int) -> int:
	match kind:
		Kind.DRAW_ONE:
			return 1
		Kind.WILD_DRAW_TWO:
			return 2
		Kind.DRAW_FIVE:
			return 5
		Kind.WILD_DRAW_COLOR:
			return -1
	return 0


static func points(kind: int, number: int) -> int:
	match kind:
		Kind.NUMBER:
			return number
		Kind.DRAW_ONE:
			return 10
		Kind.REVERSE, Kind.SKIP, Kind.FLIP, Kind.DRAW_FIVE:
			return 20
		Kind.SKIP_EVERYONE:
			return 30
		Kind.WILD:
			return 40
		Kind.WILD_DRAW_TWO:
			return 50
		Kind.WILD_DRAW_COLOR:
			return 60
	return 0


## Translation keys (see res://localization/strings.csv).
static func color_key(color: int) -> String:
	return "COLOR_" + CardColor.keys()[color]


static func kind_key(kind: int) -> String:
	return "CARD_" + Kind.keys()[kind]
