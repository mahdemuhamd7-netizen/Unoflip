extends Node
## Local player profile and statistics (user://profile.cfg). Autoloaded as
## Profile. XP and levels reward playing and winning; history keeps the last
## matches. Online accounts can sync these later (phase 7).

signal changed

const PATH := "user://profile.cfg"
const HISTORY_SIZE := 20

var games := 0
var wins := 0
var xp := 0
var streak := 0
var best_streak := 0
var points_total := 0
var history: Array = [] # [{"t": unix, "won": bool, "mode": String, "points": int, "players": int}]


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	games = int(cfg.get_value("stats", "games", 0))
	wins = int(cfg.get_value("stats", "wins", 0))
	xp = int(cfg.get_value("stats", "xp", 0))
	streak = int(cfg.get_value("stats", "streak", 0))
	best_streak = int(cfg.get_value("stats", "best_streak", 0))
	points_total = int(cfg.get_value("stats", "points_total", 0))
	history = cfg.get_value("stats", "history", [])


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("stats", "games", games)
	cfg.set_value("stats", "wins", wins)
	cfg.set_value("stats", "xp", xp)
	cfg.set_value("stats", "streak", streak)
	cfg.set_value("stats", "best_streak", best_streak)
	cfg.set_value("stats", "points_total", points_total)
	cfg.set_value("stats", "history", history)
	cfg.save(PATH)


## Level n needs 100 * (n-1)^2 XP in total: quick early levels, slower later.
func level() -> int:
	return int(floor(sqrt(xp / 100.0))) + 1


func level_progress() -> float:
	var l := level()
	var lo := 100 * (l - 1) * (l - 1)
	var hi := 100 * l * l
	return float(xp - lo) / float(hi - lo)


func win_rate() -> float:
	return 0.0 if games == 0 else float(wins) / games


## Records a finished match and returns the XP gained.
func record_match(won: bool, points: int, mode: String, players: int) -> int:
	var gained := 40 + players * 5 + (120 if won else 0) + mini(points / 5, 100)
	games += 1
	points_total += points
	if won:
		wins += 1
		streak += 1
		best_streak = maxi(best_streak, streak)
		gained += mini(streak - 1, 5) * 15 # streak bonus
	else:
		streak = 0
	xp += gained
	history.push_front({"t": int(Time.get_unix_time_from_system()), "won": won, "mode": mode, "points": points, "players": players})
	if history.size() > HISTORY_SIZE:
		history.resize(HISTORY_SIZE)
	_save()
	changed.emit()
	return gained
