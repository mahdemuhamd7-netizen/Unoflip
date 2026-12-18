class_name PileView
extends Control
## A pile on the table. Deck: a thick stack whose top shows the other side of
## the next card (as on the real double-sided deck). Discard: the last few
## played cards lying at slightly random angles.

signal pressed

var card_width: float = 160.0
var is_deck: bool = false
var _cards: Array[CardView] = []
var _history: Array = [] # [{"face", "side", "rot", "off"}]


func _init(w: float = 160.0, deck: bool = false) -> void:
	card_width = w
	is_deck = deck
	custom_minimum_size = Vector2(w * 1.35, w * 1.5 * 1.25)
	mouse_filter = Control.MOUSE_FILTER_STOP
	# Positions here are absolute table coordinates: never mirror them for RTL.
	layout_direction = Control.LAYOUT_DIRECTION_LTR
	for i in (4 if deck else 5):
		var cv := CardView.new(w)
		cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cv.pivot_offset = cv.size / 2.0
		# Lying on the table, seen at an angle.
		cv.depth = 3.2
		cv.tilt_x = -26.0
		cv.visible = false
		add_child(cv)
		_cards.append(cv)
	resized.connect(_layout)


func _gui_input(event: InputEvent) -> void:
	if (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) \
			or (event is InputEventScreenTouch and event.pressed):
		pressed.emit()
		accept_event()


func top_card() -> CardView:
	if is_deck:
		return _cards[_cards.size() - 1]
	for i in range(_cards.size() - 1, -1, -1):
		if _cards[i].visible:
			return _cards[i]
	return _cards[0]


func top_global_rect() -> Rect2:
	var center := global_position + size / 2.0
	return Rect2(center - Vector2(card_width, card_width * 1.5) / 2.0, Vector2(card_width, card_width * 1.5))


## Deck: `face` is the top card's visible (other) side; `count` cards left.
func set_deck(face: Dictionary, side: int, count: int, playable: bool) -> void:
	var layers := clampi(ceili(count / 25.0), 1, _cards.size()) if count > 0 else 0
	for i in _cards.size():
		var cv := _cards[i]
		cv.visible = i >= _cards.size() - layers
		cv.side = side
		cv.face = face
		cv.shadow_strength = 1.0 if i == _cards.size() - layers else 0.0
		cv.dimmed = i < _cards.size() - 1
		cv.playable = playable and i == _cards.size() - 1
	_layout()


## Discard: pushes a new top card (or resets the pile when `reset`).
func push_card(face: Dictionary, side: int, reset: bool = false) -> void:
	if face.is_empty():
		return
	if reset:
		_history.clear()
	if not _history.is_empty() and _history.back()["face"] == face and not reset:
		_history.back()["side"] = side
	else:
		_history.append({"face": face, "side": side, "rot": randf_range(-0.28, 0.28),
			"off": Vector2(randf_range(-10, 10), randf_range(-8, 8))})
	while _history.size() > _cards.size():
		_history.pop_front()
	_apply_history()


func top_face() -> Dictionary:
	return {} if _history.is_empty() else _history.back()["face"]


func _apply_history() -> void:
	for i in _cards.size():
		var cv := _cards[i]
		var hi := i - (_cards.size() - _history.size())
		cv.visible = hi >= 0
		if hi >= 0:
			var h: Dictionary = _history[hi]
			cv.face = h["face"]
			cv.side = h["side"]
			cv.rotation = h["rot"] if hi < _history.size() - 1 else h["rot"] * 0.4
			cv.set_meta("off", h["off"])
			cv.shadow_strength = 1.0 if hi == _history.size() - 1 else 0.4
	_layout()


func _layout() -> void:
	var base := size / 2.0 - Vector2(card_width, card_width * 1.5) / 2.0
	for i in _cards.size():
		var cv := _cards[i]
		if is_deck:
			cv.position = base + Vector2(-(_cards.size() - 1 - i) * 3.0, (_cards.size() - 1 - i) * 4.0)
		else:
			cv.position = base + (cv.get_meta("off") if cv.has_meta("off") else Vector2.ZERO)
