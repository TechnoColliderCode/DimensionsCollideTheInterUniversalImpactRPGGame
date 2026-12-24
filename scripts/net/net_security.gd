class_name NetSecurity

## Transport & credential security primitives.
##
## Uses GODOT NATIVE cryptographic primitives only (never hand-rolled ciphers):
##   - Crypto.hmac_digest(SHA256, key, msg)  -> HMAC-SHA256
##   - Crypto.generate_random_bytes(n)       -> CSPRNG
##   - HashingContext (SHA256)               -> plain hashing for non-secret use
##
## Passwords:   PBKDF2-HMAC-SHA256 (implemented over native HMAC), constant-time verify.
## Transport:   pre-shared-key handshake -> per-direction AES-256-CBC + HMAC + monotonic counter.
##
## SECURITY NOTE: a pre-shared key baked into the client build is NOT true transport
## security against a determined reverser (the key is recoverable from the binary).
## It is strong *obfuscation + integrity + replay protection* for a hobby/small
## title. For real TLS-grade security, terminate TLS at a reverse proxy in front of
## this TCP server instead.

const PROTOCOL_VERSION := 1

const KEY_BYTES := 32
const IV_BYTES := 16
const HMAC_BYTES := 32
const CIPHER_BLOCK := 16

## Default PSK material for the handshake. MUST be overridden in production via the
## shared module constant below or the server --psk argument. This is only a fallback.
const DEFAULT_PSK := "dimensions-collide-online-2026-do-not-ship-this-psk"


## ---- PSK ----
## Where the running PSK lives. Set once at startup (module _init or server args) so
## client and server agree. Stored as cryptographically-derived key bytes.
static var _psk_key: PackedByteArray = _initial_psk()


static func set_psk(psk: String) -> void:
	_psk_key = _derive_seed_key(psk)


static func get_psk_fingerprint() -> String:
	return hmac_sha256(_psk_key, "PSK-MAGIC".to_utf8_buffer()).hex_encode().substr(0, 16)


## The current effective PSK key bytes (after any --psk override). Used by both
## client handshake and server handshake so they always agree.
static func get_psk_key() -> PackedByteArray:
	return _psk_key.duplicate()


static func _initial_psk() -> PackedByteArray:
	return _derive_seed_key(DEFAULT_PSK)


static func _derive_seed_key(secret: String) -> PackedByteArray:
	return sha256(secret.to_utf8_buffer())


## ---- Hashing / HMAC primitives (native) ----

static func sha256(data: PackedByteArray) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish()


static func hmac_sha256(key: PackedByteArray, msg: PackedByteArray) -> PackedByteArray:
	return Crypto.new().hmac_digest(HashingContext.HASH_SHA256, key, msg)


## ---- PBKDF2-HMAC-SHA256 (over native HMAC) ----
## dkLen in bytes; standard PBKDF2 from RFC 2898.
static func pbkdf2(password: PackedByteArray, salt: PackedByteArray, iterations: int, dk_len: int = 32) -> PackedByteArray:
	var result := PackedByteArray()
	result.resize(dk_len)
	var blocks := ceili(dk_len * 1.0 / 32)
	var block := PackedByteArray()
	block.resize(32)
	for i in range(1, int(blocks) + 1):
		var u := salt.duplicate()
		# INT(i) block index is 4 bytes BIG-ENDIAN per RFC 2898 (Godot's encode_u32 is
		# little-endian, so write the bytes explicitly).
		u.append((i >> 24) & 0xFF)
		u.append((i >> 16) & 0xFF)
		u.append((i >> 8) & 0xFF)
		u.append(i & 0xFF)
		var ux := hmac_sha256(password, u)
		block = ux.duplicate()
		var t := ux.duplicate()
		for j in range(1, iterations):
			ux = hmac_sha256(password, ux)
			for k in block.size():
				block[k] ^= ux[k]
			t = block.duplicate()
		var copy_len := mini(32, dk_len - (i - 1) * 32)
		for c in copy_len:
			result[(i - 1) * 32 + c] = t[c]
	return result


## Constant-time comparison to avoid timing-based credential enumeration.
static func constant_time_compare(a: PackedByteArray, b: PackedByteArray) -> bool:
	if a.size() != b.size():
		return false
	var diff := 0
	for i in a.size():
		diff |= (a[i] ^ b[i])
	return diff == 0


## ---- Per-connection session key derivation ----
## Each side generates a random nonce; both nonces + PSK are mixed to a session seed,
## from which INDEPENDENT per-direction key sets are derived (HKDF-like split):
##   - c2s (client->server) and s2c (server->client) each get an AES key, IV base and
##     HMAC key. A monotonic counter unique to each direction authenticates ordering.
## Both peers must derive with (my_nonce, peer_nonce) ordering matching which nonce they
## treat as their own.
static func derive_session_keys(psk: PackedByteArray, my_nonce: PackedByteArray, peer_nonce: PackedByteArray) -> Dictionary:
	var joined := PackedByteArray()
	joined.append_array(my_nonce)
	joined.append_array(peer_nonce)
	var seed := hmac_sha256(psk, joined)
	# 4 HKDF-derived shares -> order: c2s.key, c2s.iv, c2s.hmac, s2c.key, s2c.iv, s2c.hmac
	var okm := _hkdf_extract_expand(seed, 4 * (KEY_BYTES + IV_BYTES))
	var c2s := {
		"key": okm.slice(0, KEY_BYTES),
		"iv": okm.slice(KEY_BYTES, KEY_BYTES + IV_BYTES),
		"hmac": okm.slice(KEY_BYTES + IV_BYTES, KEY_BYTES * 2 + IV_BYTES),
	}
	var s2c := {
		"key": okm.slice(KEY_BYTES * 2 + IV_BYTES, KEY_BYTES * 3 + IV_BYTES),
		"iv": okm.slice(KEY_BYTES * 3 + IV_BYTES, KEY_BYTES * 3 + IV_BYTES * 2),
		"hmac": okm.slice(KEY_BYTES * 3 + IV_BYTES * 2, KEY_BYTES * 4 + IV_BYTES * 2),
	}
	return {"c2s": c2s, "s2c": s2c}


# HKDF-Expand emulation (RFC 5869) using HMAC-SHA256, output length okm_len bytes.
static func _hkdf_extract_expand(prk: PackedByteArray, okm_len: int) -> PackedByteArray:
	var okm := PackedByteArray()
	var t := PackedByteArray()
	var counter := 1
	while okm.size() < okm_len:
		var input := PackedByteArray()
		input.append_array(t)
		input.append(counter)
		t = hmac_sha256(prk, input)
		okm.append_array(t)
		counter += 1
	return okm.slice(0, okm_len)


## ---- AES-256-CBC (native AESContext) ----

## Derive a unique, unpredictable-per-position IV for a message so AES-CBC never
## reuses an IV within a session (defeats block-equality leakage).
static func message_iv(base_iv: PackedByteArray, counter: int) -> PackedByteArray:
	var c := PackedByteArray()
	c.resize(COUNTER_LOCAL)
	c.encode_u32(0, counter)
	return hmac_sha256(base_iv, c).slice(0, IV_BYTES)


const COUNTER_LOCAL := 4


static func encrypt_cbc(key: PackedByteArray, iv: PackedByteArray, plaintext: PackedByteArray, counter: int = -1) -> PackedByteArray:
	var padded := pkcs7_pad(plaintext)
	var ctx := AESContext.new()
	var use_iv := iv
	if counter >= 0:
		use_iv = message_iv(iv, counter)
	ctx.start(AESContext.MODE_CBC_ENCRYPT, key, use_iv)
	var out := ctx.update(padded)
	ctx.finish()
	return out


static func decrypt_cbc(key: PackedByteArray, iv: PackedByteArray, ciphertext: PackedByteArray, counter: int = -1) -> PackedByteArray:
	if ciphertext.size() == 0 or ciphertext.size() % CIPHER_BLOCK != 0:
		return PackedByteArray()
	var ctx := AESContext.new()
	var use_iv := iv
	if counter >= 0:
		use_iv = message_iv(iv, counter)
	ctx.start(AESContext.MODE_CBC_DECRYPT, key, use_iv)
	var out := ctx.update(ciphertext)
	ctx.finish()
	return pkcs7_unpad(out)


static func pkcs7_pad(data: PackedByteArray) -> PackedByteArray:
	var pad_len := CIPHER_BLOCK - (data.size() % CIPHER_BLOCK)
	if pad_len == 0:
		pad_len = CIPHER_BLOCK
	var pad := PackedByteArray()
	pad.resize(pad_len)
	for i in pad_len:
		pad[i] = pad_len
	var result := data.duplicate()
	result.append_array(pad)
	return result


static func pkcs7_unpad(data: PackedByteArray) -> PackedByteArray:
	if data.is_empty():
		return PackedByteArray()
	var pad_len := int(data[data.size() - 1])
	if pad_len < 1 or pad_len > CIPHER_BLOCK or pad_len > data.size():
		return PackedByteArray()
	for i in range(data.size() - pad_len, data.size()):
		if data[i] != pad_len:
			return PackedByteArray()
	return data.slice(0, data.size() - pad_len)


## ---- Stream obfuscation (before keys exist) ----
## Cheap nonlinear channel-mixing so passive sniffers see opaque bytes until the
## handshake establishes real per-session AES keys. NOT encryption on its own.
## `offset` is the absolute keystream position (bytes already processed in this
## direction); used for lockstep incremental (re)frame-mixing across TCP reads.
static func stream_mix(secret: PackedByteArray, data: PackedByteArray, offset: int = 0) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(data.size())
	var keystream := _key_schedule(secret, offset + data.size())
	for i in data.size():
		out[i] = data[i] ^ keystream[offset + i]
	return out


static func _key_schedule(secret: PackedByteArray, length: int) -> PackedByteArray:
	var out := PackedByteArray()
	var counter := 0
	while out.size() < length:
		var block_input := PackedByteArray()
		block_input.append_array(secret)
		var c := PackedByteArray()
		c.resize(4)
		c.encode_s32(0, counter)
		block_input.append_array(c)
		out.append_array(sha256(block_input))
		counter += 1
	return out.slice(0, length)


## ---- Random helpers ----

static func random_bytes(n: int) -> PackedByteArray:
	return Crypto.new().generate_random_bytes(n)


## Constant-time-safe authentication token comparison (with length guard).
static func tokens_equal(a: String, b: String) -> bool:
	if a.length() != b.length():
		return false
	return constant_time_compare(a.to_utf8_buffer(), b.to_utf8_buffer())
