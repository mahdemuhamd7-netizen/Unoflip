class_name RelayCrypto
extends RefCounted
## Encryption for traffic through the public relay: anybody can subscribe to
## a public MQTT broker, so every message between a player and the room host
## is AES-256-CBC encrypted with an HMAC-SHA256 tag. Each player picks a fresh
## random AES key and sends it to the host encrypted with the host's RSA key.

static var _crypto := Crypto.new()


static func random_key() -> PackedByteArray:
	return _crypto.generate_random_bytes(32)


static func _mac_key(key: PackedByteArray) -> PackedByteArray:
	var b := key.duplicate()
	b.append_array("flipside-mac".to_utf8_buffer())
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(b)
	return h.finish()


static func encrypt(key: PackedByteArray, text: String) -> String:
	var data := text.to_utf8_buffer()
	var pad := 16 - data.size() % 16
	for i in pad:
		data.append(pad)
	var iv := _crypto.generate_random_bytes(16)
	var aes := AESContext.new()
	aes.start(AESContext.MODE_CBC_ENCRYPT, key, iv)
	var ct := aes.update(data)
	aes.finish()
	var blob := iv
	blob.append_array(ct)
	var tag := _crypto.hmac_digest(HashingContext.HASH_SHA256, _mac_key(key), blob)
	blob.append_array(tag)
	return Marshalls.raw_to_base64(blob)


## Returns "" if the message was tampered with or is not for this key.
static func decrypt(key: PackedByteArray, b64: String) -> String:
	if key.size() != 32 or b64.length() > 400000:
		return ""
	var blob := Marshalls.base64_to_raw(b64)
	if blob.size() < 64 or (blob.size() - 48) % 16 != 0:
		return ""
	var body := blob.slice(0, blob.size() - 32)
	var tag := blob.slice(blob.size() - 32)
	var expect := _crypto.hmac_digest(HashingContext.HASH_SHA256, _mac_key(key), body)
	if not _crypto.constant_time_compare(tag, expect):
		return ""
	var aes := AESContext.new()
	aes.start(AESContext.MODE_CBC_DECRYPT, key, body.slice(0, 16))
	var pt := aes.update(body.slice(16))
	aes.finish()
	var pad := pt[pt.size() - 1] if pt.size() > 0 else 0
	if pad < 1 or pad > 16:
		return ""
	return pt.slice(0, pt.size() - pad).get_string_from_utf8()


static func new_rsa() -> CryptoKey:
	return _crypto.generate_rsa(2048)


static func rsa_encrypt(public_pem: String, data: PackedByteArray) -> PackedByteArray:
	var k := CryptoKey.new()
	if k.load_from_string(public_pem, true) != OK:
		return PackedByteArray()
	return _crypto.encrypt(k, data)


static func rsa_decrypt(key: CryptoKey, data: PackedByteArray) -> PackedByteArray:
	return _crypto.decrypt(key, data)
