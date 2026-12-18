extends Node
## Sound effects + vibration. Autoloaded as AudioManager.
## - Creates "Music" and "SFX" buses and keeps them in sync with GameSettings.
## - Plays the right sound for every rules-engine event (play_event).
## - Every Button in the game clicks automatically.
## - Several voices so overlapping sounds don't cut each other off; bursts of
##   the same sound (dealing 28 cards) are throttled.

const SOUND_DIR := "res://assets/sounds/"
const VOICES := 10
const MIN_REPEAT := {"draw": 0.06, "deal": 0.05, "click": 0.03, "play": 0.04}
const PITCH_JITTER := {"play": 0.08, "draw": 0.1, "deal": 0.12}
const VIBRATE := {"last_card": 60, "caught": 120, "penalty": 80, "flip": 50, "win": 150}

var _streams := {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _last_played := {}

# --- Music: two players for crossfades. light/dark share tempo and length,
# so switching sides keeps the beat (same playback position).
const MUSIC_DIR := "res://assets/music/"
var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _music_current := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_bus("Music")
	_ensure_bus("SFX")
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_players.append(p)
	_load_sounds()
	_music_a = _make_music_player()
	_music_b = _make_music_player()
	apply_volumes()
	GameSettings.changed.connect(func(section: String, _k: String, _v: Variant) -> void:
		if section == "audio":
			apply_volumes())
	get_tree().node_added.connect(_on_node_added)


func _ensure_bus(bus_name: String) -> void:
	if AudioServer.get_bus_index(bus_name) == -1:
		AudioServer.add_bus()
		var idx := AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, bus_name)
		AudioServer.set_bus_send(idx, "Master")


func _load_sounds() -> void:
	var dir := DirAccess.open(SOUND_DIR)
	if dir == null:
		push_warning("[audio] no sounds folder")
		return
	for f in dir.get_files():
		# Exported builds list "*.ogg.import"; the editor lists "*.ogg".
		var file := f.trim_suffix(".import")
		if file.get_extension() in ["ogg", "wav"]:
			var key := file.get_basename()
			if not _streams.has(key):
				_streams[key] = load(SOUND_DIR + file)


func apply_volumes() -> void:
	_set_bus("Master", float(GameSettings.get_value("audio", "master")))
	_set_bus("Music", float(GameSettings.get_value("audio", "music")))
	_set_bus("SFX", float(GameSettings.get_value("audio", "sfx")))


func _set_bus(bus_name: String, linear: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx == -1:
		return
	AudioServer.set_bus_mute(idx, linear <= 0.001)
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(linear, 0.001)))


func has_sound(sound: String) -> bool:
	return _streams.has(sound)


func play(sound: String, volume_db: float = 0.0) -> void:
	var stream: AudioStream = _streams.get(sound)
	if stream == null:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_last_played.get(sound, -10.0)) < float(MIN_REPEAT.get(sound, 0.0)):
		return
	_last_played[sound] = now
	var p := _players[_next]
	_next = (_next + 1) % VOICES
	p.stream = stream
	p.volume_db = volume_db
	var j := float(PITCH_JITTER.get(sound, 0.0))
	p.pitch_scale = 1.0 + randf_range(-j, j)
	p.play()
	if VIBRATE.has(sound):
		vibrate(int(VIBRATE[sound]))


func vibrate(ms: int) -> void:
	if bool(GameSettings.get_value("haptics", "vibration")) and OS.has_feature("mobile"):
		Input.vibrate_handheld(ms)


## Maps a GameEvent (as received from the engine or server) to a sound.
## `me` is the local player's seat, for "your turn" and win/lose.
func play_event(e: Dictionary, me: int) -> void:
	match str(e.get("type", "")):
		GameEvent.ROUND_STARTED, GameEvent.DECK_RESHUFFLED:
			play("shuffle")
		GameEvent.CARD_DEALT:
			play("deal", -4.0)
		GameEvent.CARD_PLAYED:
			var k := int(e.get("face", {}).get("k", -1))
			play("wild" if CardDefs.is_wild_kind(k) else "play")
		GameEvent.CARD_DRAWN:
			if str(e.get("reason", "")) == GameEvent.REASON_PENALTY and int(e.get("player", -1)) == me:
				play("penalty")
			else:
				play("draw")
		GameEvent.FLIPPED:
			play("flip")
		GameEvent.PLAYER_SKIPPED, GameEvent.EVERYONE_SKIPPED:
			play("skip")
		GameEvent.DIRECTION_CHANGED:
			play("reverse")
		GameEvent.COLOR_CHOSEN:
			play("color")
		GameEvent.LAST_CARD_CALLED:
			play("last_card")
		GameEvent.CAUGHT:
			play("caught")
		GameEvent.TURN_CHANGED:
			if int(e.get("player", -1)) == me:
				play("your_turn")
		GameEvent.PLAYER_FINISHED:
			play("win" if int(e.get("player", -1)) == me else "round_over")
		GameEvent.ROUND_OVER:
			if not e.has("places"):
				play("round_over")
		GameEvent.GAME_OVER:
			play("win" if int(e.get("winner", -1)) == me else "lose")


func _make_music_player() -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = "Music"
	p.volume_db = -80.0
	add_child(p)
	return p


func _music_stream(track: String) -> AudioStream:
	var path := MUSIC_DIR + track + ".ogg"
	if not ResourceLoader.exists(path):
		return null
	var st: AudioStream = load(path)
	if st is AudioStreamOggVorbis:
		(st as AudioStreamOggVorbis).loop = true
	return st


## Plays a music loop ("menu", "light", "dark") with a crossfade.
## keep_position: continue from the same point (light <-> dark switch).
func play_music(track: String, fade: float = 1.2, keep_position: bool = false) -> void:
	if track == _music_current:
		return
	var st := _music_stream(track)
	if st == null:
		return
	var from_pos := _music_a.get_playback_position() if _music_a.playing else 0.0
	# Swap players: B becomes the new one.
	var old := _music_a
	_music_a = _music_b
	_music_b = old
	_music_a.stream = st
	_music_a.volume_db = -40.0
	_music_a.play(fmod(from_pos, st.get_length()) if keep_position and st.get_length() > 0.0 else 0.0)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_music_a, "volume_db", 0.0, fade).set_trans(Tween.TRANS_SINE)
	if old.playing:
		tw.tween_property(old, "volume_db", -60.0, fade).set_trans(Tween.TRANS_SINE)
		tw.chain().tween_callback(old.stop)
	_music_current = track


func stop_music(fade: float = 1.0) -> void:
	_music_current = ""
	for p in [_music_a, _music_b]:
		if p.playing:
			var tw := create_tween()
			tw.tween_property(p, "volume_db", -60.0, fade)
			tw.tween_callback(p.stop)


## Game music follows the side of the deck.
func play_side_music(dark: bool) -> void:
	var track := "dark" if dark else "light"
	play_music(track, 0.9, _music_current == "light" or _music_current == "dark")


func _on_node_added(n: Node) -> void:
	if n is BaseButton and not n.has_meta("no_click"):
		(n as BaseButton).pressed.connect(func() -> void: play("click"))
