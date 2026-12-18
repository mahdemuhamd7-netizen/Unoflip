class_name RuleSet
extends Resource
## Match configuration. Defaults follow the official double-sided rules;
## the optional switches exist for house rules in private rooms.

@export_range(2, 10) var min_players: int = 2
@export_range(2, 5) var max_players: int = 5
@export_range(1, 15) var hand_size: int = 7
@export var target_score: int = 500
## Cards drawn when caught not calling "last card".
@export var last_card_penalty: int = 2
## Official: you may only draw when you have no playable card.
@export var allow_draw_with_playable: bool = false
## House rule: keep drawing until a playable card comes up.
@export var draw_until_playable: bool = false
## Official: Wild Draw Two / Wild Draw Color only when you hold no card of the
## active color. A digital game enforces this instead of using challenges.
@export var enforce_wild_draw_restriction: bool = true
## Play for places: when someone empties their hand they take 1st place and
## the others play on for 2nd, 3rd ... until one player is left. The match
## is then over. Off: classic rounds up to target_score.
@export var play_for_places: bool = true


func to_dict() -> Dictionary:
	return {
		"min_players": min_players,
		"max_players": max_players,
		"hand_size": hand_size,
		"target_score": target_score,
		"last_card_penalty": last_card_penalty,
		"allow_draw_with_playable": allow_draw_with_playable,
		"draw_until_playable": draw_until_playable,
		"enforce_wild_draw_restriction": enforce_wild_draw_restriction,
		"play_for_places": play_for_places,
	}


static func from_dict(d: Dictionary) -> RuleSet:
	var r := RuleSet.new()
	r.min_players = int(d.get("min_players", r.min_players))
	r.max_players = int(d.get("max_players", r.max_players))
	r.hand_size = int(d.get("hand_size", r.hand_size))
	r.target_score = int(d.get("target_score", r.target_score))
	r.last_card_penalty = int(d.get("last_card_penalty", r.last_card_penalty))
	r.allow_draw_with_playable = bool(d.get("allow_draw_with_playable", r.allow_draw_with_playable))
	r.draw_until_playable = bool(d.get("draw_until_playable", r.draw_until_playable))
	r.enforce_wild_draw_restriction = bool(d.get("enforce_wild_draw_restriction", r.enforce_wild_draw_restriction))
	r.play_for_places = bool(d.get("play_for_places", r.play_for_places))
	return r
