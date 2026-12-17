class_name AccountStore
extends RefCounted
## Guest accounts: the server issues a public key and a secret token on first
## connection; the device stores both and proves its identity with the token
## on every reconnect. Only a SHA-256 of the token is stored on the server.
## Full accounts (Google sign-in, stats, XP) move to the backend in phase 7;
## this store keeps the same key so progress can be linked later.

var _path: String
var _accounts := {} # key -> {"token_sha": String, "name": String, "created": int}
var _crypto := Crypto.new()


func _init(data_dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(data_dir)
	_path = data_dir.path_join("accounts.json")
	if FileAccess.file_exists(_path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(_path))
		if typeof(parsed) == TYPE_DICTIONARY:
			_accounts = parsed


func create() -> Dictionary:
	var key := _crypto.generate_random_bytes(12).hex_encode()
	while _accounts.has(key):
		key = _crypto.generate_random_bytes(12).hex_encode()
	var token := _crypto.generate_random_bytes(32).hex_encode()
	_accounts[key] = {"token_sha": token.sha256_text(), "name": "", "created": int(Time.get_unix_time_from_system())}
	_save()
	return {"key": key, "token": token}


func verify(key: String, token: String) -> bool:
	if key == "" or token == "" or not _accounts.has(key):
		return false
	return str(_accounts[key]["token_sha"]) == token.sha256_text()


func set_name(key: String, name: String) -> void:
	if _accounts.has(key) and _accounts[key]["name"] != name:
		_accounts[key]["name"] = name
		_save()


func count() -> int:
	return _accounts.size()


func _save() -> void:
	var tmp := _path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("[accounts] cannot write %s" % tmp)
		return
	f.store_string(JSON.stringify(_accounts))
	f.close()
	DirAccess.rename_absolute(tmp, _path)
