class_name ServerSession
extends RefCounted
## One player identity on the server. Survives disconnects: the connection
## comes and goes, the session (and its seat) stays until the grace period ends.

var key: String = ""
var name: String = "Player"
var avatar: int = 0
var conn: Variant = null          # GameServer.Conn while connected
var room_code: String = ""
var disconnected_at: float = -1.0
var muted := {}                   # keys this player muted
var last_chat_at: float = -100.0


func is_connected_now() -> bool:
	return conn != null


func public_info() -> Dictionary:
	return {"key": key, "name": name, "avatar": avatar, "connected": is_connected_now()}
