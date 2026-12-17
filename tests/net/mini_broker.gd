extends Node
## Minimal MQTT 3.1.1 broker over WebSocket, only for tests (the sandbox and
## CI cannot always reach public brokers). Supports CONNECT with last will,
## SUBSCRIBE/UNSUBSCRIBE with + and # wildcards, PUBLISH (QoS 0) with
## retained messages, PINGREQ and DISCONNECT.
##   godot --headless --path . res://tests/net/mini_broker.tscn -- --port=18830

class Client:
	var ws: WebSocketPeer
	var buf := PackedByteArray()
	var id := ""
	var subs: Array[String] = []
	var will_topic := ""
	var will_msg := ""
	var graceful := false

var _tcp := TCPServer.new()
var _clients: Array[Client] = []
var _retained := {}
var published := 0


func _ready() -> void:
	var port := 18830
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--port="):
			port = a.substr(7).to_int()
	if _tcp.listen(port, "127.0.0.1") != OK:
		push_error("broker cannot listen")
		get_tree().quit(1)
		return
	print("[broker] listening on %d" % port)


func _process(_dt: float) -> void:
	while _tcp.is_connection_available():
		var c := Client.new()
		c.ws = WebSocketPeer.new()
		c.ws.supported_protocols = PackedStringArray(["mqtt"])
		c.ws.inbound_buffer_size = 1 << 20
		c.ws.outbound_buffer_size = 1 << 22
		c.ws.max_queued_packets = 8192
		c.ws.accept_stream(_tcp.take_connection())
		_clients.append(c)
	for c: Client in _clients.duplicate():
		c.ws.poll()
		var st := c.ws.get_ready_state()
		if st == WebSocketPeer.STATE_OPEN:
			while c.ws.get_available_packet_count() > 0:
				c.buf.append_array(c.ws.get_packet())
			_parse(c)
		elif st == WebSocketPeer.STATE_CLOSED:
			_clients.erase(c)
			if not c.graceful and c.will_topic != "":
				_route(c.will_topic, c.will_msg.to_utf8_buffer(), false)


func _parse(c: Client) -> void:
	while c.buf.size() >= 2:
		var mult := 1
		var length := 0
		var i := 1
		while true:
			if i >= c.buf.size():
				return
			var b := c.buf[i]
			length += (b & 127) * mult
			mult *= 128
			i += 1
			if (b & 128) == 0:
				break
		if c.buf.size() < i + length:
			return
		var head := c.buf[0]
		var body := c.buf.slice(i, i + length)
		c.buf = c.buf.slice(i + length)
		match head & 0xF0:
			0x10:
				_connect(c, body)
			0x80:
				var pid := body.slice(0, 2)
				var p := 2
				while p < body.size():
					var tl := (body[p] << 8) | body[p + 1]
					var filter := body.slice(p + 2, p + 2 + tl).get_string_from_utf8()
					p += 3 + tl
					if not c.subs.has(filter):
						c.subs.append(filter)
					for topic in _retained:
						if _matches(filter, topic):
							_send_publish(c, topic, _retained[topic], true)
				var ack := PackedByteArray([0x90, 3])
				ack.append_array(pid)
				ack.append(0)
				c.ws.send(ack)
			0xA0:
				var tl := (body[2] << 8) | body[3]
				c.subs.erase(body.slice(4, 4 + tl).get_string_from_utf8())
				var ack := PackedByteArray([0xB0, 2])
				ack.append_array(body.slice(0, 2))
				c.ws.send(ack)
			0x30:
				var tl := (body[0] << 8) | body[1]
				var topic := body.slice(2, 2 + tl).get_string_from_utf8()
				var qos := (head >> 1) & 3
				var payload := body.slice(2 + tl + (2 if qos > 0 else 0))
				_route(topic, payload, (head & 1) == 1)
			0xC0:
				c.ws.send(PackedByteArray([0xD0, 0]))
			0xE0:
				c.graceful = true
				c.ws.close()


func _connect(c: Client, body: PackedByteArray) -> void:
	var p := 2 + ((body[0] << 8) | body[1]) # protocol name
	p += 1 # level
	var flags := body[p]
	p += 3 # flags + keepalive
	var idl := (body[p] << 8) | body[p + 1]
	c.id = body.slice(p + 2, p + 2 + idl).get_string_from_utf8()
	p += 2 + idl
	if flags & 0x04:
		var tl := (body[p] << 8) | body[p + 1]
		c.will_topic = body.slice(p + 2, p + 2 + tl).get_string_from_utf8()
		p += 2 + tl
		var ml := (body[p] << 8) | body[p + 1]
		c.will_msg = body.slice(p + 2, p + 2 + ml).get_string_from_utf8()
	c.ws.send(PackedByteArray([0x20, 2, 0, 0]))


func _route(topic: String, payload: PackedByteArray, retain: bool) -> void:
	published += 1
	if retain:
		if payload.is_empty():
			_retained.erase(topic)
		else:
			_retained[topic] = payload
	for c in _clients:
		for f in c.subs:
			if _matches(f, topic):
				_send_publish(c, topic, payload, false)
				break


func _send_publish(c: Client, topic: String, payload: PackedByteArray, retain: bool) -> void:
	if c.ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	var t := topic.to_utf8_buffer()
	var body := PackedByteArray([t.size() >> 8, t.size() & 255])
	body.append_array(t)
	body.append_array(payload)
	var out := PackedByteArray([0x31 if retain else 0x30])
	var n := body.size()
	while true:
		var d := n % 128
		n = n / 128
		out.append(d | (128 if n > 0 else 0))
		if n == 0:
			break
	out.append_array(body)
	c.ws.send(out)


func _matches(filter: String, topic: String) -> bool:
	var f := filter.split("/")
	var t := topic.split("/")
	for i in f.size():
		if f[i] == "#":
			return true
		if i >= t.size():
			return false
		if f[i] != "+" and f[i] != t[i]:
			return false
	return f.size() == t.size()
