class_name ServerConfig
extends RefCounted
## Server settings, overridable from the command line:
##   godot --headless --path . res://server/server_main.tscn -- --port=8910 --grace=60

var port: int = Protocol.DEFAULT_PORT
var bind: String = "*"
var data_path: String = "user://server_data"
var max_connections: int = 2000
## Seconds a disconnected player keeps their seat before being replaced.
var grace_seconds: float = 60.0
## Seconds a player has to act before the server plays for them.
var turn_seconds: float = 30.0
## Quick-match rooms start after this wait once 2+ players are in.
var quick_wait_seconds: float = 15.0
var quick_room_size: int = 4
var round_pause_seconds: float = 6.0
var bot_delay_seconds: float = 1.2
## Closes rooms where nobody is connected anymore.
var empty_room_ttl: float = 120.0
var idle_timeout: float = 30.0
var max_messages_per_second: int = 30
var chat_cooldown: float = 1.0
## Points needed to win a match (tests use a lower value).
var target_score: int = 500


func parse(args: PackedStringArray) -> void:
	# Hosting platforms (Render, Railway, ...) choose the port via $PORT.
	if OS.has_environment("PORT"):
		port = OS.get_environment("PORT").to_int()
	for a in args:
		if not a.begins_with("--") or not a.contains("="):
			continue
		var kv := a.substr(2).split("=", true, 1)
		var k := kv[0]
		var v := kv[1]
		match k:
			"port": port = v.to_int()
			"bind": bind = v
			"data": data_path = v
			"max-connections": max_connections = v.to_int()
			"grace": grace_seconds = v.to_float()
			"turn": turn_seconds = v.to_float()
			"quick-wait": quick_wait_seconds = v.to_float()
			"quick-size": quick_room_size = clampi(v.to_int(), 2, 10)
			"round-pause": round_pause_seconds = v.to_float()
			"bot-delay": bot_delay_seconds = v.to_float()
			"empty-ttl": empty_room_ttl = v.to_float()
			"idle-timeout": idle_timeout = v.to_float()
			"target-score": target_score = maxi(1, v.to_int())
