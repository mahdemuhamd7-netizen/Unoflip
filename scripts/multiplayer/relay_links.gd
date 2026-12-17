class_name RelayLinks
extends RefCounted
## Connections that look like a WebSocketPeer to NetSession, so the same
## client code talks to a dedicated server, to the room host's phone through
## the public relay (RemoteLink), or to its own embedded host (LoopLink).

const PREFIX := "flipside/v1/"
const CLOSE_NOT_FOUND := 4404


static func up_topic(code: String) -> String:
	return PREFIX + "r/" + code + "/u"


static func down_topic(code: String, cid: String) -> String:
	return PREFIX + "r/" + code + "/d/" + cid


## In-process link from the hosting phone's NetSession to its own server.
class LoopLink:
	extends RefCounted
	var inbound_buffer_size := 0
	var server: Node
	var conn: Variant
	var _inbox: Array[String] = []
	var _state := WebSocketPeer.STATE_OPEN

	func _init(p_server: Node) -> void:
		server = p_server
		conn = server.relay_accept(_on_text, _on_closed)

	func _on_text(t: String) -> void:
		_inbox.append(t)

	func _on_closed(_code: int) -> void:
		_state = WebSocketPeer.STATE_CLOSED

	func poll() -> void:
		pass

	func get_ready_state() -> int:
		return _state

	func get_available_packet_count() -> int:
		return _inbox.size()

	func get_packet() -> PackedByteArray:
		return _inbox.pop_front().to_utf8_buffer()

	func was_string_packet() -> bool:
		return true

	func send_text(t: String) -> int:
		if _state == WebSocketPeer.STATE_OPEN and is_instance_valid(server):
			server.relay_receive(conn, t)
		return OK

	func close(_code: int = 1000, _reason: String = "") -> void:
		if _state == WebSocketPeer.STATE_OPEN:
			_state = WebSocketPeer.STATE_CLOSED
			if is_instance_valid(server):
				server.relay_close(conn)

	func get_close_code() -> int:
		return 1000


## Player -> room host through the public broker, end-to-end encrypted.
## Handshake: "hi" -> host answers with its RSA public key -> player sends a
## fresh AES key encrypted with it -> host answers "ok" -> open.
class RemoteLink:
	extends RefCounted
	var inbound_buffer_size := 0
	var mq: MqttLink
	var code: String
	var cid: String
	var _key := PackedByteArray()
	var _inbox: Array[String] = []
	var _state := WebSocketPeer.STATE_CONNECTING
	var _close_code := 1000
	var _started := 0
	var _last_hi := -10000

	const HANDSHAKE_TIMEOUT_MS := 9000

	func _init(p_mq: MqttLink, p_code: String, p_cid: String) -> void:
		mq = p_mq
		code = p_code
		cid = p_cid
		_started = Time.get_ticks_msec()
		mq.subscribe(RelayLinks.down_topic(code, cid))

	func poll() -> void:
		if _state != WebSocketPeer.STATE_CONNECTING:
			return
		var t := Time.get_ticks_msec()
		if not mq.is_ready():
			_fail(1006)
			return
		if _key.is_empty() and t - _last_hi > 1500:
			_last_hi = t
			_up({"hi": 1})
		if t - _started > HANDSHAKE_TIMEOUT_MS:
			_fail(RelayLinks.CLOSE_NOT_FOUND) # nobody hosts this code

	func on_mq(topic: String, text: String) -> void:
		if topic != RelayLinks.down_topic(code, cid) or _state == WebSocketPeer.STATE_CLOSED:
			return
		var json := JSON.new()
		if json.parse(text) != OK or typeof(json.data) != TYPE_DICTIONARY:
			return
		var d: Dictionary = json.data
		if d.has("pk") and _key.is_empty():
			var k := RelayCrypto.random_key()
			var enc := RelayCrypto.rsa_encrypt(str(d["pk"]), k)
			if enc.is_empty():
				return
			_key = k
			_up({"k": Marshalls.raw_to_base64(enc)})
		elif d.has("ok") and not _key.is_empty():
			_state = WebSocketPeer.STATE_OPEN
		elif d.has("e") and not _key.is_empty():
			var plain := RelayCrypto.decrypt(_key, str(d["e"]))
			if plain != "":
				_inbox.append(plain)
		elif d.has("closed"):
			_fail(1000)

	func _up(d: Dictionary) -> void:
		d["c"] = cid
		mq.publish(RelayLinks.up_topic(code), JSON.stringify(d))

	func _fail(c: int) -> void:
		_close_code = c
		_state = WebSocketPeer.STATE_CLOSED
		if mq.is_ready():
			mq.unsubscribe(RelayLinks.down_topic(code, cid))

	func get_ready_state() -> int:
		return _state

	func get_available_packet_count() -> int:
		return _inbox.size()

	func get_packet() -> PackedByteArray:
		return _inbox.pop_front().to_utf8_buffer()

	func was_string_packet() -> bool:
		return true

	func send_text(t: String) -> int:
		if _state != WebSocketPeer.STATE_OPEN or not mq.is_ready():
			return ERR_UNAVAILABLE
		_up({"e": RelayCrypto.encrypt(_key, t)})
		return OK

	func close(c: int = 1000, _reason: String = "") -> void:
		if _state == WebSocketPeer.STATE_CLOSED:
			return
		if mq.is_ready():
			_up({"bye": 1})
		_fail(c)

	func get_close_code() -> int:
		return _close_code
