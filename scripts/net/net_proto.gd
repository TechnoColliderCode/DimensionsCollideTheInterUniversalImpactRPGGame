class_name NetProto

## Wire framing for the TCP stream.
##
## Two layers:
##   1. Length-prefixed frames carry either protobuf-style JSON messages (pre-keys) or
##      a single encrypted "secure packet" once the per-session AES keys exist.
##   2. Encrypted packets are: [ 4-byte counter ] [ ciphertext ] [ 32-byte HMAC ].
##
## Frames are XOR-mixed with a stream derived from a shared secret so that passive
## sniffers see opaque bytes until real keys are negotiated (obfuscation, not
## encryption — see NetSecurity).

const HEADER_SIZE := 4
const MAX_MESSAGE_SIZE := 1 << 20
const COUNTER_BYTES := 4
const HMAC_BYTES := 32
const CIPHER_BLOCK_MIN := 16


## ---- Frame encoding / decoding ----

static func encode(msg: Dictionary, mix_secret: PackedByteArray = PackedByteArray()) -> PackedByteArray:
	var payload: PackedByteArray = JSON.stringify(msg).to_utf8_buffer()
	var frame := _pack_frame(payload)
	if not mix_secret.is_empty():
		frame = NetSecurity.stream_mix(mix_secret, frame)
	return frame


# Build a length-prefixed frame (no authn/encryption).
static func _pack_frame(payload: PackedByteArray) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(HEADER_SIZE)
	out.encode_u32(0, payload.size())
	out.append_array(payload)
	return out


## Public length-prefixed frame for payloads that are already secured/ciphered by the
## caller (e.g. an encrypted packet). Used by the transport's send path.
static func pack_frame(payload: PackedByteArray) -> PackedByteArray:
	return _pack_frame(payload)


## Parse a stream buffer into complete frames. Returns remaining buffer + frames.
## `mix_secret` must be set if the stream is currently obfuscated.
static func extract_frames(buffer: PackedByteArray, mix_secret: PackedByteArray = PackedByteArray()) -> Dictionary:
	var stream := buffer
	if not mix_secret.is_empty():
		stream = NetSecurity.stream_mix(mix_secret, buffer)
	var frames: Array = []
	var offset := 0
	while stream.size() - offset >= HEADER_SIZE:
		var size := stream.decode_u32(offset)
		if size == 0 or size > MAX_MESSAGE_SIZE:
			return {"frames": [], "remaining": PackedByteArray(), "corrupt": true}
		if stream.size() - offset - HEADER_SIZE < size:
			break
		var start := offset + HEADER_SIZE
		frames.append(stream.slice(start, start + size))
		offset = start + size
	return {"frames": frames, "remaining": stream.slice(offset), "corrupt": false}


## ---- Secure packet (post-handshake) ----

## Build an authenticated + encrypted packet. `counter` MUST be monotonic and unique
## per direction & AES key pair. Format:
##   [ counter u32 ][ AES-CBC ciphertext ][ HMAC-SHA256(key_hmac, counter || ciphertext) ]
static func encode_secure(msg: Dictionary, aes_key: PackedByteArray, iv: PackedByteArray,
		hmac_key: PackedByteArray, counter: int) -> PackedByteArray:
	var json: PackedByteArray = JSON.stringify(msg).to_utf8_buffer()
	json = NetSecurity.encrypt_cbc(aes_key, iv, json, counter)
	var header := PackedByteArray()
	header.resize(COUNTER_BYTES)
	header.encode_u32(0, counter)
	var body := PackedByteArray()
	body.append_array(header)
	body.append_array(json)
	var tag := NetSecurity.hmac_sha256(hmac_key, body)
	body.append_array(tag)
	return body


## Decrypt/verify a secure packet. Returns Dictionary {"msg": Dictionary, "counter": int}
## or {} if authn/decrypt fails.
static func decode_secure(packet: PackedByteArray, aes_key: PackedByteArray, iv: PackedByteArray,
		hmac_key: PackedByteArray) -> Dictionary:
	if packet.size() < COUNTER_BYTES + CIPHER_BLOCK_MIN + HMAC_BYTES:
		return {}
	var counter := packet.decode_u32(0)
	var body_len := packet.size() - HMAC_BYTES
	var body := packet.slice(0, body_len)
	var tag := packet.slice(body_len)
	var expected := NetSecurity.hmac_sha256(hmac_key, body)
	if not NetSecurity.constant_time_compare(tag, expected):
		return {}
	var cipher := packet.slice(COUNTER_BYTES, body_len)
	var plain := NetSecurity.decrypt_cbc(aes_key, iv, cipher, counter)
	if plain.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(plain.get_string_from_utf8())
	if not (parsed is Dictionary):
		return {}
	return {"msg": parsed, "counter": counter}


## ---- Sanitization ----

static func sanitize_text(text: Variant, max_length: int) -> String:
	if not (text is String):
		return ""
	return text.strip_edges().substr(0, max_length)
