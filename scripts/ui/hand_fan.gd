class_name HandFan
extends Control
## Cards held in a fan like a real hand: an arc with each card rotated,
## smooth re-layout when cards come and go, playable cards raised, and a 3D
## lean on the card under the finger. Also used (small, non-interactive) to
## show opponents' hands from behind.

signal card_pressed(card_id: int)
signal card_selected(card_id: int)

var card_width: float = 140.0
var interactive: bool = true
var max_spread_deg: float = 34.0
var arc_drop: float = 0.9 # how strongly the outer cards dip
## Resting 3D lean of every card: negative = lying back on the table, the
## top edge further away (opponents' cards), 0 = held upright.
var rest_tilt: float = 0.0
var depth: float = 0.0

var _cards: Array[CardView] = []
var _hover: CardView
## Double-tap to play: the first tap lifts the card, a second tap on the
## same card plays it.
var _selected_id := -1
var _targets := {} # CardView -> final local position after the current layout


func _init(w: float = 140.0, p_interactive: bool = true) -> void:
	card_width = w
	interactive = p_interactive
	custom_minimum_size = Vector2(w * 3.0, w * 1.5 + w * 0.3)
	mouse_filter = Control.MOUSE_FILTER_PASS
	# Positions here are absolute table coordinates: never mirror them for RTL.
	layout_direction = Control.LAYOUT_DIRECTION_LTR
	resized.connect(_layout.bind(false))


## entries: [{"id": int, "face": Dictionary, "playable": bool}]
func set_cards(entries: Array, side: int, dim_unplayable: bool) -> void:
	var by_id := {}
	for c in _cards:
		by_id[c.card_id] = c
	var next: Array[CardView] = []
	for i in entries.size():
		var e: Dictionary = entries[i]
		var id := int(e.get("id", -1 - i))
		var cv: CardView = by_id.get(id)
		if cv == null:
			cv = CardView.new(card_width)
			cv.card_id = id
			cv.interactive = interactive
			cv.depth = depth
			cv.tilt_x = rest_tilt
			cv.pivot_offset = Vector2(card_width / 2.0, card_width * 1.5 * 1.6)
			if interactive:
				cv.pressed.connect(_on_card_tap)
				cv.mouse_entered.connect(_on_hover.bind(cv))
				cv.mouse_exited.connect(_on_unhover.bind(cv))
			else:
				cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(cv)
			cv.position = Vector2(size.x / 2.0 - card_width / 2.0, size.y)
		else:
			by_id.erase(id)
		cv.side = side
		cv.face = e.get("face", {})
		cv.playable = bool(e.get("playable", false))
		cv.dimmed = dim_unplayable and not cv.playable
		next.append(cv)
	for leftover in by_id.values():
		_targets.erase(leftover)
		(leftover as CardView).queue_free()
	_cards = next
	if card_by_id(_selected_id) == null:
		_selected_id = -1
	for i in _cards.size():
		move_child(_cards[i], i)
	_layout(true)


func card_by_id(id: int) -> CardView:
	for c in _cards:
		if c.card_id == id:
			return c
	return null


func cards() -> Array[CardView]:
	return _cards


## Global rect where a card with this id sits once the fan settles
## (or the middle of the fan).
func global_rect_of(id: int) -> Rect2:
	var c := card_by_id(id)
	if c != null:
		var p: Vector2 = _targets.get(c, c.position)
		return Rect2(global_position + p, c.size)
	return Rect2(global_position + Vector2(size.x / 2.0 - card_width / 2.0, 0), Vector2(card_width, card_width * 1.5))


func _layout(animated: bool) -> void:
	var n := _cards.size()
	if n == 0:
		return
	var h := card_width * 1.5
	var avail := maxf(size.x - card_width, card_width)
	var spacing := minf(card_width * 0.78, avail / maxf(1.0, n - 1))
	var spread := minf(max_spread_deg, 5.0 * (n - 1))
	for i in n:
		var t := 0.0 if n == 1 else float(i) / (n - 1) * 2.0 - 1.0 # -1 .. 1
		var cv := _cards[i]
		var x := size.x / 2.0 + t * spacing * (n - 1) / 2.0 - card_width / 2.0
		var y := size.y - h - 4.0 + absf(t) * absf(t) * card_width * 0.3 * arc_drop
		if cv.card_id == _selected_id and interactive:
			y -= card_width * 0.45
		elif cv == _hover:
			y -= card_width * 0.32
		var target_pos := Vector2(x, y)
		_targets[cv] = target_pos
		var target_rot := deg_to_rad(t * spread / 2.0)
		var old: Tween = cv.get_meta("lay_tw") if cv.has_meta("lay_tw") else null
		if old != null and old.is_valid():
			old.kill()
		if animated:
			var tw := cv.create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			cv.set_meta("lay_tw", tw)
			tw.tween_property(cv, "position", target_pos, 0.28)
			tw.tween_property(cv, "rotation", target_rot, 0.28)
		else:
			cv.position = target_pos
			cv.rotation = target_rot


func _on_card_tap(cid: int) -> void:
	if cid == _selected_id:
		_selected_id = -1
		card_pressed.emit(cid)
		return
	var old := card_by_id(_selected_id)
	if old != null:
		old.create_tween().tween_property(old, "tilt_x", rest_tilt, 0.2)
	_selected_id = cid
	var cv := card_by_id(cid)
	if cv != null:
		cv.create_tween().tween_property(cv, "tilt_x", rest_tilt - 16.0, 0.18)
	AudioManager.play("click")
	_layout(true)
	card_selected.emit(cid)


func clear_selection() -> void:
	if _selected_id != -1:
		_selected_id = -1
		_layout(true)


func _on_hover(cv: CardView) -> void:
	_hover = cv
	var tw := cv.create_tween().set_parallel(true)
	tw.tween_property(cv, "tilt_x", rest_tilt - 14.0, 0.18)
	_layout(true)


func _on_unhover(cv: CardView) -> void:
	if _hover == cv:
		_hover = null
	var tw := cv.create_tween()
	tw.tween_property(cv, "tilt_x", rest_tilt, 0.2)
	_layout(true)


## Celebrates the cards: a quick 3D wave across the fan (your turn, etc.).
func wave() -> void:
	for i in _cards.size():
		var cv := _cards[i]
		var tw := cv.create_tween()
		tw.tween_interval(i * 0.04)
		tw.tween_property(cv, "tilt_x", rest_tilt - 22.0, 0.15)
		tw.tween_property(cv, "tilt_x", rest_tilt, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## FLIP: every card turns over one after the other.
func flip_all(entries: Array, new_side: int, stagger: float = 0.05) -> void:
	for i in mini(entries.size(), _cards.size()):
		_cards[i].flip_to(entries[i].get("face", {}), new_side, 0.5, i * stagger)
