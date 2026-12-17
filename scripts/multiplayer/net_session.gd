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
var _ws: WebSocketPeer
var _want_online := false
var _hello_sent := false
var _retry_at := 0.0
var _backoff := 1.0
var _opened_at := 0.0
var _last_rx := 0.0
var _last_ping := 0.0
var _fatal := false


func _ready() -> void:
	_load_identity()


func now() -> float:
	return Time.get_ticks_msec() / 1000.0


# ===========================================================================
# Public API
# ===========================================================================

func connect_to_server(p_url: String) -> void:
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
	var err := _ws.connect_to_url(url)
	if err != OK:
		_ws = null
		_schedule_retry()
		return
	_set_state(State.RECONNECTING if key != "" and state != State.OFFLINE else State.CONNECTING)


func _process(_dt: float) -> void:
	if _ws == null:
		if _want_online and not _fatal and now() >= _retry_at:
			_open()
		return
	_ws.poll()
	var st := _ws.get_ready_state()
	var t := now()
	match st:
		WebSocketPeer.STATE_OPEN:
			if not _hello_sent:
				_last_rx = t
				_send_hello()
			while _ws != null and _ws.get_available_packet_count() > 0:
				var pkt := _ws.get_packet()
				_last_rx = t
				var d := Protocol.decode(pkt.get_string_from_utf8())
				if not d.is_empty():
					_handle(d)
			if _ws == null:
				return
			if t - _last_ping > PING_INTERVAL:
				_last_ping = t
				_raw_send({"t": Protocol.PING, "time": Time.get_ticks_msec()})
			if t - _last_rx > DEAD_LINK_SECONDS:
				# Mobile networks often leave half-open sockets: force a reconnect.
				_ws.close()
				_ws = null
				_schedule_retry()
		WebSocketPeer.STATE_CONNECTING:
			if t - _opened_at > CONNECT_TIMEOUT:
				_ws.close()
				_ws = null
				_schedule_retry()
		WebSocketPeer.STATE_CLOSED:
			var code := _ws.get_close_code()
			_ws = null
			if code == 4001 or code == 4002:
				_fatal = true # wrong version, or this account opened elsewhere
				_set_state(State.OFFLINE)
				return
			_schedule_retry()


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
			welcomed.emit(key)
		Protocol.ROOM_STATE:
			room = d.get("room", {})
			if not bool(room.get("quick", false)):
				searching = false
			room_updated.emit(room)
		Protocol.ROOM_LIST:
			room_list_received.emit(d.get("rooms", []))
		Protocol.LEFT_ROOM:
			room = {}
			view = {}
			searching = false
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
