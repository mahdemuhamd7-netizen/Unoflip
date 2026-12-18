extends Node
## FLIPSIDE dedicated, authoritative game server.
##
##   godot --headless --path . res://server/server_main.tscn -- --port=8910
##
## Transport: WebSocket (TCPServer + WebSocketPeer). In production it sits
## behind a TLS reverse proxy (Caddy) so phones connect with wss://.
## All state lives here; clients send intents and receive redacted updates.

class Conn:
	var id: int
	var ws: WebSocketPeer          # null for relay connections
	var sink: Callable             # relay: delivers text to the player
	var closer: Callable           # relay: tells the transport we closed
	var session: ServerSession
	var opened_at: float
	var last_seen: float
	var window_start: float
	var window_count: int = 0
	var strikes: int = 0

## Relay mode: the server runs inside the hosting phone and its connections
## come from RelayHost (public MQTT broker) instead of a listening socket.
var relay_mode := false
var config := ServerConfig.new()
var rng := RandomNumberGenerator.new()
var sessions := {} # key -> ServerSession
var rooms := {}    # code -> ServerRoom
var accounts: AccountStore

var _tcp := TCPServer.new()
var _conns := {}   # id -> Conn
var _next_id := 1
var _stats_at := 0.0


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


func _ready() -> void:
	rng.randomize()
	if relay_mode:
		config.data_path = "user://relay_host"
		accounts = AccountStore.new(config.data_path)
		return
	config.parse(OS.get_cmdline_user_args())
	accounts = AccountStore.new(config.data_path)
	var err := _tcp.listen(config.port, config.bind)
	if err != OK:
		push_error("[server] cannot listen on port %d: %s" % [config.port, error_string(err)])
		get_tree().quit(1)
		return
	print("[server] FLIPSIDE server v%d listening on %s:%d (grace %ss, turn %ss)" % [
		Protocol.VERSION, config.bind, config.port, config.grace_seconds, config.turn_seconds])


func _process(_dt: float) -> void:
	if not relay_mode:
		_accept()
	_poll()
	var t := now()
	for code in rooms.keys():
		var room: ServerRoom = rooms.get(code)
		if room != null:
			room.tick(t)
	if t - _stats_at > 60.0:
		_stats_at = t
		_gc_sessions(t)
		print("[server] conns=%d sessions=%d rooms=%d accounts=%d" % [_conns.size(), sessions.size(), rooms.size(), accounts.count()])


# ===========================================================================
# Connections
# ===========================================================================

func _accept() -> void:
	while _tcp.is_connection_available():
		var stream := _tcp.take_connection()
		if _conns.size() >= config.max_connections:
			stream.disconnect_from_host()
			continue
		var ws := WebSocketPeer.new()
		ws.inbound_buffer_size = 65536
		ws.outbound_buffer_size = 1 << 20
		ws.max_queued_packets = 4096
		if ws.accept_stream(stream) != OK:
			continue
		var c := Conn.new()
		c.id = _next_id
		_next_id += 1
		c.ws = ws
		c.opened_at = now()
		c.last_seen = c.opened_at
		c.window_start = c.opened_at
		_conns[c.id] = c


func _poll() -> void:
	var t := now()
	for id in _conns.keys():
		var c: Conn = _conns.get(id)
		if c == null:
			continue
		if c.ws == null:
			if t - c.last_seen > config.idle_timeout:
				close_conn(c, 4000, "idle")
			continue
		c.ws.poll()
		var state := c.ws.get_ready_state()
		if state == WebSocketPeer.STATE_OPEN:
			while c.ws.get_available_packet_count() > 0:
				var pkt := c.ws.get_packet()
				if not c.ws.was_string_packet():
					continue
				c.last_seen = t
				_on_text(c, pkt.get_string_from_utf8())
				if not _conns.has(id):
					break
			if _conns.has(id) and t - c.last_seen > config.idle_timeout:
				close_conn(c, 4000, "idle")
		elif state == WebSocketPeer.STATE_CONNECTING:
			if t - c.opened_at > 10.0:
				_drop(c)
		elif state == WebSocketPeer.STATE_CLOSED:
			_drop(c)


func _drop(c: Conn) -> void:
	if not _conns.has(c.id):
		return
	_conns.erase(c.id)
	var s := c.session
	c.session = null
	if s != null and s.conn == c:
		s.conn = null
		s.disconnected_at = now()
		var room: ServerRoom = rooms.get(s.room_code)
		if room != null:
			room.on_disconnect(s)


# --- relay connections (RelayHost) ---------------------------------------

func relay_accept(sink: Callable, closer: Callable) -> Conn:
	var c := Conn.new()
	c.id = _next_id
	_next_id += 1
	c.sink = sink
	c.closer = closer
	c.opened_at = now()
	c.last_seen = c.opened_at
	c.window_start = c.opened_at
	_conns[c.id] = c
	return c


func relay_receive(c: Conn, text: String) -> void:
	if c != null and _conns.has(c.id):
		c.last_seen = now()
		_on_text(c, text)


func relay_close(c: Conn) -> void:
	if c != null:
		_drop(c)


func close_conn(c: Conn, code: int, reason: String) -> void:
	if c.ws != null:
		c.ws.close(code, reason)
	else:
		_drop(c)
		if c.closer.is_valid():
			c.closer.call(code)


func send_to(s: ServerSession, msg: Dictionary) -> void:
	if s == null or s.conn == null:
		return
	_send(s.conn, msg)


func _send(c: Conn, msg: Dictionary) -> void:
	if c.ws == null:
		if _conns.has(c.id) and c.sink.is_valid():
			c.sink.call(Protocol.encode(msg))
	elif c.ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		c.ws.send_text(Protocol.encode(msg))


func _error(c: Conn, code: String, req: String = "") -> void:
	_send(c, {"t": Protocol.ERROR, "code": code, "req": req})


# ===========================================================================
# Messages
# ===========================================================================

func _on_text(c: Conn, text: String) -> void:
	var t := now()
	if t - c.window_start >= 1.0:
		c.window_start = t
		c.window_count = 0
	c.window_count += 1
	if c.window_count > config.max_messages_per_second:
		c.strikes += 1
		_error(c, Protocol.ERR_RATE_LIMIT)
		if c.strikes > 5:
			close_conn(c, 4008, "flood")
		return
	var d := Protocol.decode(text, Protocol.MAX_MESSAGE_BYTES)
	if d.is_empty():
		_error(c, Protocol.ERR_BAD_MESSAGE)
		return
	var type: String = d["t"]
	if type == Protocol.PING:
		_send(c, {"t": Protocol.PONG, "time": d.get("time", 0)})
		return
	if type == Protocol.HELLO:
		_hello(c, d)
		return
	var s := c.session
	if s == null:
		_error(c, Protocol.ERR_NOT_AUTHENTICATED, type)
		return
	var err := ""
	match type:
		Protocol.CREATE_ROOM:
			err = _create_room(s, d)
		Protocol.JOIN_ROOM:
			err = _join_room(s, str(d.get("code", "")).to_upper().strip_edges())
		Protocol.LEAVE_ROOM, Protocol.CANCEL_QUICK:
			err = _leave_room(s)
		Protocol.LIST_ROOMS:
			_send(c, {"t": Protocol.ROOM_LIST, "rooms": list_public_rooms()})
		Protocol.QUICK_MATCH:
			err = _quick_match(s)
		Protocol.KICK:
			var room := _room_of(s)
			err = Protocol.ERR_NOT_IN_ROOM if room == null else room.kick(s, str(d.get("key", "")))
		Protocol.ADD_BOT:
			var room := _room_of(s)
			err = Protocol.ERR_NOT_IN_ROOM if room == null else room.add_bot(s, int(d.get("level", 1)))
		Protocol.START_GAME:
			var room := _room_of(s)
			err = Protocol.ERR_NOT_IN_ROOM if room == null else room.start_match(s)
		Protocol.ACTION:
			var room := _room_of(s)
			if room == null:
				err = Protocol.ERR_NOT_IN_ROOM
			else:
				var aerr := room.handle_action(s, d.get("action"))
				if aerr != "":
					_send(c, {"t": Protocol.ACTION_REJECTED, "error": aerr})
					room.send_full(s) # resync the client
		Protocol.CHAT:
			var room := _room_of(s)
			err = Protocol.ERR_NOT_IN_ROOM if room == null else room.chat(s, str(d.get("kind", "")), int(d.get("id", -1)))
		Protocol.MUTE:
			var target := str(d.get("key", ""))
			if bool(d.get("muted", true)):
				# Bounded: a client can't grow server memory with endless mutes.
				if s.muted.size() < 64 and target.length() <= 64:
					s.muted[target] = true
			else:
				s.muted.erase(target)
		_:
			err = Protocol.ERR_BAD_MESSAGE
	if err != "":
		_error(c, err, type)


func _hello(c: Conn, d: Dictionary) -> void:
	if int(d.get("v", 0)) != Protocol.VERSION:
		_error(c, Protocol.ERR_VERSION, Protocol.HELLO)
		close_conn(c, 4001, "version")
		return
	var key := str(d.get("key", ""))
	var token := str(d.get("token", ""))
	var issued_token := ""
	if not accounts.verify(key, token):
		var acc := accounts.create()
		key = acc["key"]
		issued_token = acc["token"]
	var name := Protocol.clean_name(d.get("name", ""), Protocol.MAX_NAME_LENGTH)
	if name == "":
		name = "Player"
	accounts.set_name(key, name)
	var s: ServerSession = sessions.get(key)
	if s == null:
		s = ServerSession.new()
		s.key = key
		sessions[key] = s
	if s.conn != null and s.conn != c:
		# Same account on a new connection (network switch, second device):
		# the newest connection wins.
		var old: Conn = s.conn
		old.session = null
		_error(old, Protocol.ERR_REPLACED)
		close_conn(old, 4002, "replaced")
	if c.session != null and c.session != s:
		c.session.conn = null
	s.conn = c
	s.disconnected_at = -1.0
	s.name = name
	s.avatar = clampi(int(d.get("avatar", 0)), 0, Protocol.AVATAR_COUNT - 1)
	c.session = s
	var room: ServerRoom = rooms.get(s.room_code)
	if room == null:
		s.room_code = ""
	var welcome := {"t": Protocol.WELCOME, "key": key, "room": s.room_code}
	if issued_token != "":
		welcome["token"] = issued_token
	_send(c, welcome)
	if room != null:
		room.on_reconnect(s)


func _room_of(s: ServerSession) -> ServerRoom:
	return rooms.get(s.room_code)


func _create_room(s: ServerSession, d: Dictionary) -> String:
	if _room_of(s) != null:
		return Protocol.ERR_ALREADY_IN_ROOM
	var room := _new_room()
	var rn := Protocol.clean_name(d.get("name", ""), Protocol.MAX_ROOM_NAME_LENGTH)
	room.room_name = rn if rn != "" else "%s's room" % s.name
	room.max_players = clampi(int(d.get("max_players", 4)), 2, 5)
	room.is_public = bool(d.get("public", false))
	return room.add_member(s)


func _join_room(s: ServerSession, code: String) -> String:
	var current := _room_of(s)
	if current != null:
		if current.code == code:
			current.on_reconnect(s)
			return ""
		return Protocol.ERR_ALREADY_IN_ROOM
	var room: ServerRoom = rooms.get(code)
	if room == null:
		return Protocol.ERR_ROOM_NOT_FOUND
	return room.add_member(s)


func _leave_room(s: ServerSession) -> String:
	var room := _room_of(s)
	if room == null:
		_send(s.conn, {"t": Protocol.QUEUE_STATE, "searching": false})
		return ""
	room.remove_member(s.key, "left")
	return ""


func _quick_match(s: ServerSession) -> String:
	if _room_of(s) != null:
		return Protocol.ERR_ALREADY_IN_ROOM
	var target: ServerRoom = null
	for code in rooms:
		var r: ServerRoom = rooms[code]
		if r.is_quick and not r.in_match and not r.match_finished and not r.is_full():
			if target == null or r.members.size() > target.members.size():
				target = r
	if target == null:
		target = _new_room()
		target.is_quick = true
		target.is_public = true
		target.room_name = "Quick Match"
		target.max_players = config.quick_room_size
	target.quick_deadline = now() + config.quick_wait_seconds
	_send(s.conn, {"t": Protocol.QUEUE_STATE, "searching": true})
	return target.add_member(s)


func list_public_rooms() -> Array:
	var out := []
	for code in rooms:
		var r: ServerRoom = rooms[code]
		if r.is_public and not r.is_quick and not r.in_match and not r.is_full():
			out.append(r.public_info())
	return out


func _new_room() -> ServerRoom:
	var code := ""
	while code == "" or rooms.has(code):
		code = ""
		for i in Protocol.ROOM_CODE_LENGTH:
			code += Protocol.ROOM_CODE_ALPHABET[rng.randi_range(0, Protocol.ROOM_CODE_ALPHABET.length() - 1)]
	var room := ServerRoom.new(self, code)
	rooms[code] = room
	return room


func close_room(code: String) -> void:
	var room: ServerRoom = rooms.get(code)
	if room == null:
		return
	rooms.erase(code)
	for k in room.members:
		var b: ServerSession = sessions.get(k)
		if b != null and b.is_bot():
			sessions.erase(k)
	for k in room._audience():
		var s: ServerSession = sessions.get(k)
		if s != null and s.room_code == code:
			s.room_code = ""
			send_to(s, {"t": Protocol.LEFT_ROOM, "reason": "closed", "code": code})


func _gc_sessions(t: float) -> void:
	for key in sessions.keys():
		var s: ServerSession = sessions[key]
		if s.conn == null and s.room_code == "" and s.disconnected_at > 0.0 and t - s.disconnected_at > 600.0:
			sessions.erase(key)
