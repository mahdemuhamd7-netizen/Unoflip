class_name MqttLink
extends RefCounted
## Small MQTT 3.1.1 client over WebSocket (from Secret Mafia), extended with
## retained publish, unsubscribe and a "last will". Connects players through a
## free public MQTT broker, so the game works online with no paid server.

signal ready_ok
signal message(topic: String, text: String)
signal lost
signal subscribed

const URLS := [
	"wss://broker.hivemq.com:8884/mqtt",
	"wss://broker.emqx.io:8084/mqtt",
	"wss://test.mosquitto.org:8081/mqtt",
]
const KEEPALIVE := 20

## Tests point this at a local broker.
static var url_override: String = ""

var ws := WebSocketPeer.new()
var state := 0 # 0 closed, 1 connecting, 2 waiting CONNACK, 3 ready
var buf := PackedByteArray()
var client_id := ""
var will_topic := ""
var will_text := ""
var started := 0
var last_send := 0
var next_pid := 1


static func broker_count() -> int:
	return 1 if url_override != "" else URLS.size()


func open(url_index: int, id: String, w_topic := "", w_text := "") -> void:
	client_id = id
	will_topic = w_topic
	will_text = w_text
	buf.clear()
	ws = WebSocketPeer.new()
	ws.supported_protocols = PackedStringArray(["mqtt"])
	ws.inbound_buffer_size = 1 << 20
	ws.outbound_buffer_size = 1 << 20
	var url: String = url_override if url_override != "" else URLS[url_index % URLS.size()]
	state = 1 if ws.connect_to_url(url) == OK else 0
	started = Time.get_ticks_msec()
	if state == 0:
		lost.emit.call_deferred()


func is_ready() -> bool:
	return state == 3


func poll() -> void:
	if state == 0:
		return
	ws.poll()
	var st := ws.get_ready_state()
	if st == WebSocketPeer.STATE_OPEN:
		if state == 1:
			_send_connect()
			state = 2
		while ws.get_available_packet_count() > 0:
			buf.append_array(ws.get_packet())
		_parse()
		if state == 3 and Time.get_ticks_msec() - last_send > KEEPALIVE * 500:
			_raw(PackedByteArray([0xC0, 0])) # PINGREQ
	elif st == WebSocketPeer.STATE_CLOSED:
		state = 0
		lost.emit()
		return
	if state in [1, 2] and Time.get_ticks_msec() - started > 8000:
		close(false)


func subscribe(topic: String) -> void:
	var body := _pid()
	body.append_array(_str(topic))
	body.append(0) # QoS 0
	_packet(0x82, body)


func unsubscribe(topic: String) -> void:
	var body := _pid()
	body.append_array(_str(topic))
	_packet(0xA2, body)


func publish(topic: String, text: String, retain := false) -> void:
	var body := _str(topic)
	body.append_array(text.to_utf8_buffer())
	_packet(0x31 if retain else 0x30, body)


func close(graceful := true) -> void:
	if state == 0:
		return
	if graceful and state == 3:
		_raw(PackedByteArray([0xE0, 0])) # DISCONNECT: no last will
	ws.close()
	state = 0
	if not graceful:
		lost.emit()


## Drops the socket without DISCONNECT, like a phone losing its network
## (the broker then publishes the last will). Used by tests.
func drop() -> void:
	ws = WebSocketPeer.new()
	state = 0
	lost.emit()


func _pid() -> PackedByteArray:
	var body := PackedByteArray([next_pid >> 8, next_pid & 255])
	next_pid = next_pid % 60000 + 1
	return body


func _send_connect() -> void:
	var body := _str("MQTT")
	body.append(4) # MQTT 3.1.1
	var flags := 0x02 # clean session
	if will_topic != "":
		flags |= 0x04
	body.append(flags)
	body.append(KEEPALIVE >> 8)
	body.append(KEEPALIVE & 255)
	body.append_array(_str(client_id))
	if will_topic != "":
		body.append_array(_str(will_topic))
		body.append_array(_str(will_text))
	_packet(0x10, body)


func _parse() -> void:
	while buf.size() >= 2:
		var mult := 1
		var length := 0
		var i := 1
		while true:
			if i >= buf.size():
				return
			var b := buf[i]
			length += (b & 127) * mult
			mult *= 128
			i += 1
			if (b & 128) == 0:
				break
			if i > 4:
				close(false)
				return
		if buf.size() < i + length:
			return
		var kind := buf[0] & 0xF0
		var qos := (buf[0] >> 1) & 3
		var body := buf.slice(i, i + length)
		buf = buf.slice(i + length)
		match kind:
			0x20: # CONNACK
				if body.size() >= 2 and body[1] == 0:
					state = 3
					ready_ok.emit()
				else:
					close(false)
			0x90: # SUBACK
				subscribed.emit()
			0x30: # PUBLISH
				if body.size() >= 2:
					var tl := (body[0] << 8) | body[1]
					var topic := body.slice(2, 2 + tl).get_string_from_utf8()
					var start := 2 + tl + (2 if qos > 0 else 0)
					message.emit(topic, body.slice(start).get_string_from_utf8())


func _str(s: String) -> PackedByteArray:
	var b := s.to_utf8_buffer()
	var out := PackedByteArray([b.size() >> 8, b.size() & 255])
	out.append_array(b)
	return out


func _packet(head: int, body: PackedByteArray) -> void:
	var out := PackedByteArray([head])
	var n := body.size()
	while true:
		var d := n % 128
		n = n / 128
		out.append(d | (128 if n > 0 else 0))
		if n == 0:
			break
	out.append_array(body)
	_raw(out)


func _raw(p: PackedByteArray) -> void:
	if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		ws.send(p, WebSocketPeer.WRITE_MODE_BINARY)
		last_send = Time.get_ticks_msec()
