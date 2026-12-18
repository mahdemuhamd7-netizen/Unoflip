class_name NetSession
extends Node
## Client side of the online game. Autoloaded as `Net`; tests create several
## instances to act as different phones.
##
## - Keeps the connection alive: heartbeat every few seconds, detects dead
##   mobile links (no traffic for 12 s) and reconnects with back-off.
## - Stores the server-issued key/token so a reconnect, an app restart or a
##   network switch puts the player straight back into their room or match.
## - Holds the latest room and match view; screens just listen to signals.

signal state_changed(state: int)
signal welcomed(key: String)
signal room_updated(room: Dictionary)
signal room_list_received(rooms: Array)
signal left_room(reason: String)
signal queue_changed(searching: bool)
signal match_updated(events: Array, view: Dictionary, full: bool)
signal action_rejected(error: String)
signal chat_received(from_key: String, kind: String, id: int)
signal player_status_changed(key: String, connected: bool, bot: bool)
signal server_error(code: String, request: String)

enum State { OFFLINE, CONNECTING, ONLINE, RECONNECTING }

const PING_INTERVAL := 4.0
const DEAD_LINK_SECONDS := 12.0
const CONNECT_TIMEOUT := 8.0
const MAX_BACKOFF := 8.0

var url: String = ""
var identity_path: String = "user://net_identity.cfg"
var display_name: String = "Player"
var avatar: int = 0

var state: int = State.OFFLINE
var key: String = ""
var room: Dictionary = {}
var view: Dictionary = {}
var searching: bool = false
var latency_ms: int = -1
var muted := {}

var _token: String = ""
var _ws: Variant = null # WebSocketPeer, or a RelayLinks link (same interface)
var _want_online := false
var _hello_sent := false
var _retry_at := 0.0
var _backoff := 1.0
var _opened_at := 0.0
var _last_rx := 0.0
var _last_ping := 0.0
var _fatal := false

# --- Relay mode (no dedicated server): the phone that creates a room hosts
# the authoritative GameServer itself; others reach it through a free public
# MQTT broker, end-to-end encrypted (see RelayHost / RelayLinks).
const ROOM_GIVE_UP_SECONDS := 150.0
var relay := false
var directory := {}           # code -> public room info seen on the broker
var _mq: MqttLink
var _mq_id := ""
var _mq_ok_once := false
var _mq_retry_at := 0.0
var _mq_backoff := 1.0
var _broker := 0
var _host: RelayHost
var _target_code := ""        # room this client is in / joining
var _pending_cmd := {}        # sent right after the room host welcomes us
var _ids := {}                # room code -> [key, token] issued by that host
var _lost_since := -1.0
var _link_seq := 0
var _list_at := -1.0
var _quick_at := -1.0
var _merge_check := 0.0
var _merge_to := ""


func _ready() -> void:
	_load_identity()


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


# ===========================================================================
# Public API
# ===========================================================================

func connect_to_server(p_url: String) -> void:
	if p_url.begins_with("local"):
		# Offline game on this phone: an embedded host, no network at all.
		url = p_url
		relay = true
		_want_online = true
		_fatal = false
		_set_state(State.ONLINE)
		return
	if p_url.begins_with("relay"):
		url = p_url
		relay = true
		_want_online = true
		_fatal = false
		if _mq == null:
			_mq_start()
		return
	relay = false
	url = p_url
	_want_online = true
	_fatal = false
	_backoff = 1.0
	if _ws != null:
		_ws.close()
		_ws = null
	_open()


func disconnect_from_server() -> void:
	_want_online = false
	room = {}
	view = {}
	if relay:
		_end_room_link()
		if _mq != null:
			_mq.close(true)
		_mq = null
		_set_state(State.OFFLINE)
		return
	if _ws != null:
		_ws.close(1000, "bye")
	_ws = null
	_set_state(State.OFFLINE)


func is_online() -> bool:
	return state == State.ONLINE


func in_room() -> bool:
	return not room.is_empty()


func in_match() -> bool:
	return not view.is_empty() and bool(view.get("in_match", false))


func is_host() -> bool:
	return in_room() and str(room.get("host", "")) == key


func create_room(room_name: String, max_players: int, public: bool) -> void:
	_send({"t": Protocol.CREATE_ROOM, "name": room_name, "max_players": max_players, "public": public})


func join_room(code: String) -> void:
	_send({"t": Protocol.JOIN_ROOM, "code": code.strip_edges().to_upper()})


func leave_room() -> void:
	_send({"t": Protocol.LEAVE_ROOM})


func list_rooms() -> void:
	_send({"t": Protocol.LIST_ROOMS})


func quick_match() -> void:
	_send({"t": Protocol.QUICK_MATCH})


func cancel_quick_match() -> void:
	_send({"t": Protocol.CANCEL_QUICK})


func kick(player_key: String) -> void:
	_send({"t": Protocol.KICK, "key": player_key})


## Host only: adds a computer player (AiPlayer.Level) to the room.
func add_bot(level: int) -> void:
	_send({"t": Protocol.ADD_BOT, "level": level})


func is_local() -> bool:
	return url.begins_with("local")


func start_game() -> void:
	_send({"t": Protocol.START_GAME})


## `action` is a GameAction dictionary; the server ignores "player".
func send_action(action: Dictionary) -> void:
	var a := action.duplicate()
	a.erase("player")
	_send({"t": Protocol.ACTION, "action": a})


func send_chat(kind: String, id: int) -> void:
	_send({"t": Protocol.CHAT, "kind": kind, "id": id})


func set_muted(player_key: String, value: bool) -> void:
	if value:
		muted[player_key] = true
	else:
		muted.erase(player_key)
	_send({"t": Protocol.MUTE, "key": player_key, "muted": value})


func set_profile(p_name: String, p_avatar: int) -> void:
	display_name = Protocol.clean_name(p_name, Protocol.MAX_NAME_LENGTH)
	avatar = clampi(p_avatar, 0, Protocol.AVATAR_COUNT - 1)
	_save_identity()
	if is_online():
		_send_hello() # updates name/avatar on the server


func legal_actions() -> Array:
	return view.get("legal", [])


# ===========================================================================
# Connection loop
# ===========================================================================

func _open() -> void:
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 1 << 20
	_hello_sent = false
	_opened_at = now()
	var err: int = _ws.connect_to_url(url)
	if err != OK:
		_ws = null
		_schedule_retry()
		return
	_set_state(State.RECONNECTING if key != "" and state != State.OFFLINE else State.CONNECTING)


func _process(_dt: float) -> void:
	if relay:
		_process_relay()
		return
	if _ws == null:
		if _want_online and not _fatal and now() >= _retry_at:
			_open()
		return
	_ws.poll()
	_poll_link(now())


func _poll_link(t: float) -> void:
	var st: int = _ws.get_ready_state()
	match st:
		WebSocketPeer.STATE_OPEN:
			if not _hello_sent:
				_last_rx = t
				_send_hello()
			while _ws != null and _ws.get_available_packet_count() > 0:
				var pkt: PackedByteArray = _ws.get_packet()
				_last_rx = t
				var d := Protocol.decode(pkt.get_string_from_utf8())
				if not d.is_empty():
					_handle(d)
			if _ws == null:
				return
			if t - _last_ping > PING_INTERVAL:
				_last_ping = t
				_raw_send({"t": Protocol.PING, "time": Time.get_ticks_msec()})
			if t - _last_rx > DEAD_LINK_SECONDS and not (_ws is RelayLinks.LoopLink):
				# Mobile networks often leave half-open sockets: force a reconnect.
				_ws.close()
				_link_lost()
		WebSocketPeer.STATE_CONNECTING:
			if t - _opened_at > (CONNECT_TIMEOUT * 2.0 if relay else CONNECT_TIMEOUT):
				_ws.close()
				_link_lost()
		WebSocketPeer.STATE_CLOSED:
			var code: int = _ws.get_close_code()
			_ws = null
			if code == 4001 or code == 4002:
				_fatal = true # wrong version, or this account opened elsewhere
				_end_room_link()
				_set_state(State.OFFLINE)
				return
			if relay and code == RelayLinks.CLOSE_NOT_FOUND and not in_room():
				_target_code = ""
				_pending_cmd = {}
				searching = false
				server_error.emit(Protocol.ERR_ROOM_NOT_FOUND, Protocol.JOIN_ROOM)
				return
			_link_lost()


func _link_lost() -> void:
	_ws = null
	if not relay:
		_schedule_retry()
		return
	if _target_code == "" and _host == null:
		return
	if _lost_since < 0.0:
		_lost_since = now()
	_retry_at = now() + _backoff
	_backoff = minf(_backoff * 2.0, MAX_BACKOFF)
	_set_state(State.RECONNECTING)


func _schedule_retry() -> void:
	if not _want_online:
		_set_state(State.OFFLINE)
		return
	_retry_at = now() + _backoff
	_backoff = minf(_backoff * 2.0, MAX_BACKOFF)
	_set_state(State.RECONNECTING)


func _send_hello() -> void:
	_hello_sent = true
	_raw_send({"t": Protocol.HELLO, "v": Protocol.VERSION, "key": key, "token": _token, "name": display_name, "avatar": avatar})


func _send(msg: Dictionary) -> void:
	if relay:
		_relay_send(msg)
		return
	if not is_online():
		server_error.emit("NET_ERR_OFFLINE", str(msg.get("t", "")))
		return
	_raw_send(msg)


func _raw_send(msg: Dictionary) -> void:
	if _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.send_text(Protocol.encode(msg))


func _set_state(s: int) -> void:
	if s != state:
		state = s
		state_changed.emit(s)


# ===========================================================================
# Incoming
# ===========================================================================

func _handle(d: Dictionary) -> void:
	match str(d["t"]):
		Protocol.WELCOME:
			key = str(d.get("key", ""))
			if d.has("token"):
				_token = str(d["token"])
			if relay:
				_lost_since = -1.0
				if _target_code != "" and _host == null:
					_ids[_target_code] = [key, _token]
			else:
				_save_identity()
			_backoff = 1.0
			_set_state(State.ONLINE)
			if str(d.get("room", "")) == "" and in_room():
				# The room ended while we were away.
				room = {}
				view = {}
				left_room.emit("closed")
			for k in muted:
				_raw_send({"t": Protocol.MUTE, "key": k, "muted": true})
			if not _pending_cmd.is_empty():
				_raw_send(_pending_cmd)
				_pending_cmd = {}
			welcomed.emit(key)
		Protocol.ROOM_STATE:
			room = d.get("room", {})
			if relay:
				_target_code = str(room.get("code", ""))
				if _host != null:
					_host.on_room_state(room)
			if not bool(room.get("quick", false)):
				searching = false
			room_updated.emit(room)
		Protocol.ROOM_LIST:
			room_list_received.emit(d.get("rooms", []))
		Protocol.LEFT_ROOM:
			room = {}
			view = {}
			searching = false
			if relay:
				_end_room_link()
				if _merge_to != "":
					# Quietly moving to a fuller quick-match room.
					var target := _merge_to
					_merge_to = ""
					searching = true
					_relay_join(target)
					return
			left_room.emit(str(d.get("reason", "left")))
		Protocol.QUEUE_STATE:
			searching = bool(d.get("searching", false))
			queue_changed.emit(searching)
		Protocol.MATCH_UPDATE:
			view = d.get("view", {})
			match_updated.emit(d.get("events", []), view, bool(d.get("full", false)))
		Protocol.ACTION_REJECTED:
			action_rejected.emit(str(d.get("error", "")))
		Protocol.CHAT_MSG:
			var from := str(d.get("from", ""))
			if not muted.has(from):
				chat_received.emit(from, str(d.get("kind", "")), int(d.get("id", -1)))
		Protocol.PLAYER_STATUS:
			player_status_changed.emit(str(d.get("key", "")), bool(d.get("connected", false)), bool(d.get("bot", false)))
		Protocol.PONG:
			latency_ms = Time.get_ticks_msec() - int(d.get("time", 0))
		Protocol.ERROR:
			server_error.emit(str(d.get("code", "")), str(d.get("req", "")))


# ===========================================================================
# Identity
# ===========================================================================

func _load_identity() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(identity_path) != OK:
		return
	key = str(cfg.get_value("identity", "key", ""))
	_token = str(cfg.get_value("identity", "token", ""))
	display_name = str(cfg.get_value("profile", "name", display_name))
	avatar = int(cfg.get_value("profile", "avatar", avatar))


func _save_identity() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("identity", "key", key)
	cfg.set_value("identity", "token", _token)
	cfg.set_value("profile", "name", display_name)
	cfg.set_value("profile", "avatar", avatar)
	cfg.save(identity_path)


# ===========================================================================
# Relay mode
# ===========================================================================

func _process_relay() -> void:
	var t := now()
	if is_local():
		if _ws != null:
			_ws.poll()
			_poll_link(t)
		return
	if _mq == null:
		if _want_online and t >= _mq_retry_at:
			_mq_start()
		return
	_mq.poll()
	if _mq == null:
		return
	if _ws != null:
		_ws.poll()
		_poll_link(t)
	elif _target_code != "" and _host == null and _mq.is_ready() and t >= _retry_at:
		_open_remote()
	if _lost_since > 0.0 and _ws == null and t - _lost_since > ROOM_GIVE_UP_SECONDS:
		_room_gone()
	if _list_at > 0.0 and t - _list_at > 1.2:
		_list_at = -1.0
		room_list_received.emit(_public_rooms(false))
	if _quick_at > 0.0 and t - _quick_at > 1.5:
		_quick_at = -1.0
		_quick_decide()
	if t - _merge_check > 2.0:
		_merge_check = t
		_maybe_merge_quick()


func _mq_start() -> void:
	_mq_id = "fs" + Crypto.new().generate_random_bytes(6).hex_encode()
	_mq = MqttLink.new()
	_mq.ready_ok.connect(_on_mq_ready)
	_mq.lost.connect(_on_mq_lost)
	_mq.message.connect(_on_mq_message)
	_mq.open(_broker, _mq_id, RelayLinks.PREFIX + "bye", JSON.stringify({"m": _mq_id}))
	if state == State.OFFLINE:
		_set_state(State.CONNECTING)


func _on_mq_ready() -> void:
	_mq_ok_once = true
	_mq_backoff = 1.0
	_mq.subscribe(RelayLinks.PREFIX + "pub/+")
	if _host != null:
		_host.mq = _mq
		_host.on_mq_ready()
	if _ws == null and _target_code == "":
		_set_state(State.ONLINE)
		welcomed.emit(key)
	elif _host != null:
		_set_state(State.ONLINE)


func _on_mq_lost() -> void:
	_mq = null
	if not _mq_ok_once:
		_broker = (_broker + 1) % MqttLink.broker_count() # try the next public broker
	_mq_retry_at = now() + _mq_backoff
	_mq_backoff = minf(_mq_backoff * 2.0, MAX_BACKOFF)
	if _ws != null and _ws is RelayLinks.RemoteLink:
		_ws = null
		if _lost_since < 0.0:
			_lost_since = now()
	if _want_online:
		_set_state(State.RECONNECTING)


func _on_mq_message(topic: String, text: String) -> void:
	if topic.begins_with(RelayLinks.PREFIX + "pub/"):
		var code := topic.get_slice("/", topic.get_slice_count("/") - 1)
		if text == "":
			directory.erase(code)
		else:
			var json := JSON.new()
			if json.parse(text) == OK and typeof(json.data) == TYPE_DICTIONARY:
				directory[code] = json.data
		return
	if _host != null:
		_host.on_mq(topic, text)
	if _ws != null and _ws is RelayLinks.RemoteLink:
		_ws.on_mq(topic, text)


func _relay_send(msg: Dictionary) -> void:
	var t := str(msg.get("t", ""))
	match t:
		Protocol.LIST_ROOMS:
			_list_at = now()
			return
		Protocol.QUICK_MATCH:
			if in_room() or _ws != null:
				server_error.emit(Protocol.ERR_ALREADY_IN_ROOM, t)
				return
			searching = true
			queue_changed.emit(true)
			_quick_at = now()
			return
		Protocol.CREATE_ROOM:
			if in_room() or _ws != null or _target_code != "":
				server_error.emit(Protocol.ERR_ALREADY_IN_ROOM, t)
				return
			if not is_online():
				server_error.emit("NET_ERR_OFFLINE", t)
				return
			_become_host()
			_pending_cmd = msg
			return
		Protocol.JOIN_ROOM:
			if in_room() or _ws != null or _target_code != "":
				server_error.emit(Protocol.ERR_ALREADY_IN_ROOM, t)
				return
			if not is_online():
				server_error.emit("NET_ERR_OFFLINE", t)
				return
			_relay_join(str(msg.get("code", "")))
			return
		Protocol.LEAVE_ROOM, Protocol.CANCEL_QUICK:
			_quick_at = -1.0
			_merge_to = ""
			if _host != null:
				_host.close_room() # the room lives on this phone: it ends for everyone
			elif _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
				_raw_send(msg)
			else:
				_end_room_link()
				room = {}
				view = {}
			if searching:
				searching = false
				queue_changed.emit(false)
			return
	if _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_raw_send(msg)
	else:
		server_error.emit("NET_ERR_OFFLINE", t)


func _become_host() -> void:
	_host = RelayHost.new(_mq)
	add_child(_host)
	_target_code = ""
	key = ""
	_token = ""
	_hello_sent = false
	_opened_at = now()
	_lost_since = -1.0
	_ws = RelayLinks.LoopLink.new(_host.server)


func _relay_join(code: String) -> void:
	_target_code = code.strip_edges().to_upper()
	_pending_cmd = {"t": Protocol.JOIN_ROOM, "code": _target_code}
	_lost_since = -1.0
	_backoff = 1.0
	_open_remote()


func _open_remote() -> void:
	if _mq == null or not _mq.is_ready():
		return
	var ids: Array = _ids.get(_target_code, ["", ""])
	key = str(ids[0])
	_token = str(ids[1])
	_link_seq += 1
	_hello_sent = false
	_opened_at = now()
	_ws = RelayLinks.RemoteLink.new(_mq, _target_code, "%s:%d" % [_mq_id, _link_seq])


func _end_room_link_local_state() -> void:
	if is_local():
		_set_state(State.ONLINE)


func _end_room_link() -> void:
	if _ws != null:
		_ws.close()
	_ws = null
	if _host != null:
		_host.shutdown()
		_host = null
	_target_code = ""
	_pending_cmd = {}
	_lost_since = -1.0
	if relay and _mq != null and _mq.is_ready():
		_set_state(State.ONLINE)
	_end_room_link_local_state()


func _room_gone() -> void:
	_end_room_link()
	room = {}
	view = {}
	searching = false
	left_room.emit("closed")


## Open rooms seen on the broker, freshest and fullest first.
func _public_rooms(quick: bool) -> Array:
	var unix := int(Time.get_unix_time_from_system())
	var own := str(room.get("code", ""))
	var out := []
	for code in directory:
		var r: Dictionary = directory[code]
		if bool(r.get("quick", false)) != quick or code == own:
			continue
		if absi(unix - int(r.get("ts", 0))) > 60:
			continue # stale listing from a host that went away
		if int(r.get("players", 0)) >= int(r.get("max_players", 0)):
			continue
		var c := r.duplicate()
		c["code"] = code
		out.append(c)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["players"]) != int(b["players"]):
			return int(a["players"]) > int(b["players"])
		return str(a["code"]) < str(b["code"]))
	return out


func _quick_decide() -> void:
	if not searching or in_room() or _ws != null:
		return
	var rooms := _public_rooms(true)
	if not rooms.is_empty():
		_relay_join(str(rooms[0]["code"]))
		return
	_become_host()
	_pending_cmd = {"t": Protocol.QUICK_MATCH}


## Two players pressing Quick Match at the same moment may each open a room;
## a host still alone moves to the other room (lowest code wins) so they meet.
func _maybe_merge_quick() -> void:
	if _host == null or not in_room() or not bool(room.get("quick", false)) or bool(room.get("in_match", false)):
		return
	if room.get("members", []).size() != 1:
		return
	for r in _public_rooms(true):
		if str(r["code"]) < str(room.get("code", "")):
			_merge_to = str(r["code"])
			_host.close_room()
			return
