class_name RelayHost
extends Node
## Runs on the phone that creates a room: it hosts the same authoritative
## GameServer as the dedicated server (rules, hidden hands, validation, bots,
## timers), and reaches the other players through the public MQTT broker.
## Players never talk to each other directly, only to this host, encrypted.

const GAME_SERVER := preload("res://server/game_server.gd")
const LISTING_REFRESH := 20.0

var server: Node
var mq: MqttLink
var code: String = ""
var _rsa: CryptoKey
var _pub_pem := ""
var _thread: Thread
var _remotes := {} # cid -> {"conn": Conn, "key": PackedByteArray}
var _listing_at := -100.0
var _last_room: Dictionary = {}
var _listed := false
## Limits against flooding through the public broker (anyone can publish).
const MAX_REMOTES := 24
const MAX_HANDSHAKES_PER_SECOND := 8
var _hs_window := 0.0
var _hs_count := 0


func _init(p_mq: MqttLink) -> void:
	mq = p_mq


func _ready() -> void:
	server = GAME_SERVER.new()
	server.relay_mode = true
	add_child(server)
	# Phones lose the network for a while (tunnels, switching apps): keep a
	# dropped friend's place in the room for longer.
	server.config.grace_seconds = 120.0
	if mq == null:
		# Offline game: no players to talk to, no timer pressure on the human.
		server.config.turn_seconds = 3600.0
		server.config.bot_delay_seconds = 0.9
		server.config.round_pause_seconds = 4.0
		return
	# RSA key generation takes a moment on phones: do it off the main thread.
	_thread = Thread.new()
	_thread.start(RelayCrypto.new_rsa)


func _process(_dt: float) -> void:
	if _rsa == null and _thread != null and not _thread.is_alive():
		_rsa = _thread.wait_to_finish()
		_thread = null
		_pub_pem = _rsa.save_to_string(true)
	if code != "" and _listed and now() - _listing_at > LISTING_REFRESH:
		_publish_listing(_last_room)


## Game clock that does not jump when the phone pauses the app (screen off,
## switching to another app): at most MAX_STEP seconds pass per reading, so
## coming back never looks like everyone timed out at once.
var _clock := -1.0
var _clock_real := 0


func now() -> float:
	var real := Time.get_ticks_msec()
	if _clock < 0.0:
		_clock = real / 1000.0
	else:
		_clock += minf((real - _clock_real) / 1000.0, 2.0)
	_clock_real = real
	return _clock


func _online() -> bool:
	return mq != null and mq.is_ready()


func on_mq_ready() -> void:
	mq.subscribe(RelayLinks.PREFIX + "bye")
	if code != "":
		mq.subscribe(RelayLinks.up_topic(code))
		if not _last_room.is_empty():
			_publish_listing(_last_room)


func on_room_state(room: Dictionary) -> void:
	var c := str(room.get("code", ""))
	if code == "" and c != "":
		code = c
		if _online():
			on_mq_ready()
	_last_room = room
	_publish_listing(room)


func _publish_listing(room: Dictionary) -> void:
	if code == "" or not _online():
		return
	_listing_at = now()
	var open: bool = bool(room.get("public", false)) and not bool(room.get("in_match", false)) \
		and room.get("members", []).size() < int(room.get("max_players", 0))
	if open:
		var info := {
			"code": code, "name": room.get("name", ""), "players": room.get("members", []).size(),
			"max_players": room.get("max_players", 0), "quick": room.get("quick", false),
			"ts": int(Time.get_unix_time_from_system()),
		}
		mq.publish(RelayLinks.PREFIX + "pub/" + code, JSON.stringify(info), true)
		_listed = true
	elif _listed:
		mq.publish(RelayLinks.PREFIX + "pub/" + code, "", true) # remove listing
		_listed = false


func on_mq(topic: String, text: String) -> void:
	if topic == RelayLinks.PREFIX + "bye":
		var d := _parse(text)
		var mqid := str(d.get("m", ""))
		if mqid != "":
			for cid in _remotes.keys():
				if str(cid).begins_with(mqid + ":"):
					_drop_remote(cid)
		return
	if code == "" or topic != RelayLinks.up_topic(code):
		return
	var d := _parse(text)
	var cid := str(d.get("c", ""))
	if cid == "" or cid.length() > 80:
		return
	if (d.has("hi") or d.has("k")) and not _handshake_allowed():
		return
	if d.has("hi"):
		if _pub_pem != "":
			_down(cid, {"pk": _pub_pem})
	elif d.has("k"):
		if _rsa == null:
			return
		var key := RelayCrypto.rsa_decrypt(_rsa, Marshalls.base64_to_raw(str(d["k"])))
		if key.size() != 32:
			return
		if not _remotes.has(cid) and _remotes.size() >= MAX_REMOTES:
			return
		if _remotes.has(cid):
			_drop_remote(cid)
		var conn: Variant = server.relay_accept(_send_encrypted.bind(cid, key), _on_server_closed.bind(cid))
		_remotes[cid] = {"conn": conn, "key": key}
		_down(cid, {"ok": 1})
	elif d.has("e"):
		var r: Dictionary = _remotes.get(cid, {})
		if r.is_empty():
			_down(cid, {"closed": 1}) # unknown connection: make it reconnect
			return
		var plain := RelayCrypto.decrypt(r["key"], str(d["e"]))
		if plain != "":
			server.relay_receive(r["conn"], plain)
	elif d.has("bye"):
		_drop_remote(cid)


func _handshake_allowed() -> bool:
	var t := now()
	if t - _hs_window >= 1.0:
		_hs_window = t
		_hs_count = 0
	_hs_count += 1
	return _hs_count <= MAX_HANDSHAKES_PER_SECOND


func _send_encrypted(text: String, cid: String, key: PackedByteArray) -> void:
	_down(cid, {"e": RelayCrypto.encrypt(key, text)})


func _on_server_closed(_code: int, cid: String) -> void:
	_down(cid, {"closed": 1})
	_remotes.erase(cid)


func _drop_remote(cid: String) -> void:
	var r: Dictionary = _remotes.get(cid, {})
	_remotes.erase(cid)
	if not r.is_empty():
		server.relay_close(r["conn"])


func _down(cid: String, d: Dictionary) -> void:
	if code != "" and _online():
		mq.publish(RelayLinks.down_topic(code, cid), JSON.stringify(d))


func _parse(text: String) -> Dictionary:
	if text.length() > 200000:
		return {}
	var json := JSON.new()
	if json.parse(text) != OK or typeof(json.data) != TYPE_DICTIONARY:
		return {}
	return json.data


## The host leaves: the room ends for everybody.
func close_room() -> void:
	if code != "":
		server.close_room(code)


func shutdown() -> void:
	if _listed and _online():
		mq.publish(RelayLinks.PREFIX + "pub/" + code, "", true)
	_listed = false
	if code != "" and _online():
		mq.unsubscribe(RelayLinks.up_topic(code))
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null
	queue_free()
