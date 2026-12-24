class_name ServerCore
extends Node

const DEFAULT_PORT := 7777
const MAX_CLIENTS := 64
const MAX_ROOMS := 128
const TOKEN_BYTES := 32
const SESSION_TTL_SEC := 60 * 60 * 12

const SILENCE_TIMEOUT_MSEC := 75000
const HANDSHAKE_TIMEOUT_MSEC := 10000
const MAX_FRAMES_PER_TICK := 24
const MAX_CHAT_LENGTH := 200
const MIN_PLAYERS := 2
const MAX_PLAYERS := 8

const MAX_PENDING_BYTES := 1 << 21

@export_range(1, 65535) var port: int = DEFAULT_PORT
@export var max_clients: int = MAX_CLIENTS

var _server: TCPServer
var _accounts: AccountStore
var _crypto := Crypto.new()
var _clients: Dictionary = {}
var _sessions: Dictionary = {}
var _rooms: Dictionary = {}
var _next_client_id := 0
var _next_room_id := 1


func _ready() -> void:
	_apply_cli_overrides()
	_accounts = AccountStore.new()
	_server = TCPServer.new()
	if _server.listen(port, "*") != OK:
		push_error("[ServerCore] Failed to listen on port %d" % port)
		set_process(false)
		return
	print("[ServerCore] Listening on port %d (%d accounts)" % [port, _accounts.count()])
	print("[ServerCore] PSK fingerprint: %s" % NetSecurity.get_psk_fingerprint())
	print("[ServerCore] Ready. Waiting for connections...")


func _apply_cli_overrides() -> void:
	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args()
	var psk: String = _cli_value(args, "psk")
	if not psk.is_empty():
		NetSecurity.set_psk(psk)
	var port_str := _cli_value(args, "port")
	if not port_str.is_empty():
		var p := port_str.to_int()
		if p >= 1 and p <= 65535:
			port = p


## Accepts both `--key=value` and `--key value` forms (Godot user args may be passed
## either way). Returns the value string or "" if the flag is absent.
static func _cli_value(args: Array, key: String) -> String:
	for i in args.size():
		var arg := String(args[i])
		var pref := "--" + key + "="
		if arg.begins_with(pref):
			return arg.trim_prefix(pref)
		if arg == "--" + key and i + 1 < args.size():
			return String(args[i + 1])
	return ""


func _process(_delta: float) -> void:
	while _server.is_connection_available() and _clients.size() < max_clients:
		_register_client(_server.take_connection())
	while _server.is_connection_available():
		var rejected := _server.take_connection()
		rejected.disconnect_from_host()
	for id: int in _clients.keys():
		_poll_client(id)
	_sweep_silent_clients()
	_expire_sessions()


func _register_client(socket: StreamPeerTCP) -> void:
	socket.set_no_delay(true)
	var id := _next_client_id
	_next_client_id += 1
	_clients[id] = {
		"id": id,
		"socket": socket,
		"buffer": PackedByteArray(),
		"authenticated": false,
		"secure": false,
		"username": "",
		"room_id": -1,
		"last_seen": Time.get_ticks_msec(),
		"created": Time.get_ticks_msec(),
		"counter": 0,
		"seen_max": -1,
		"rate_window_start": Time.get_ticks_msec(),
		"frames_in_window": 0,
		"recv_keys": {},
		"send_keys": {},
	}
	print("[ServerCore] Client #%d connected from %s" % [id, socket.get_connected_host()])


func _poll_client(id: int) -> void:
	var client: Dictionary = _clients.get(id, {})
	if client.is_empty():
		return
	var socket: StreamPeerTCP = client["socket"]
	socket.poll()
	if socket.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		_drop_client(id, "disconnected")
		return
	var available := socket.get_available_bytes()
	if available <= 0:
		return
	var result: Array = socket.get_data(available)
	if result[0] != OK:
		_drop_client(id, "read error")
		return
	client["last_seen"] = Time.get_ticks_msec()
	_ingest_bytes(id, result[1])


func _ingest_bytes(id: int, data: PackedByteArray) -> void:
	var client: Dictionary = _clients[id]
	var buffer: PackedByteArray = client["buffer"]
	buffer.append_array(data)
	if buffer.size() > MAX_PENDING_BYTES:
		_drop_client(id, "pending buffer overflow")
		return
	client["buffer"] = buffer
	var now_ms := Time.get_ticks_msec()
	if now_ms - int(client["rate_window_start"]) > 1000:
		client["rate_window_start"] = now_ms
		client["frames_in_window"] = 0
	while true:
		var frame_result: Dictionary = _read_next_frame(id)
		if frame_result.get("status", "") == "need_more":
			return
		if frame_result.get("status", "") == "corrupt":
			_drop_client(id, "protocol violation")
			return
		var frame: PackedByteArray = frame_result["frame"]
		client["frames_in_window"] += 1
		if int(client["frames_in_window"]) > MAX_FRAMES_PER_TICK:
			_drop_client(id, "frame rate exceeded")
			return
		_handle_frame(id, frame)


func _read_next_frame(id: int) -> Dictionary:
	var client: Dictionary = _clients[id]
	var buffer: PackedByteArray = client["buffer"]
	var secure: bool = bool(client["secure"])
	if buffer.size() < NetProto.HEADER_SIZE:
		return {"status": "need_more"}
	var size: int
	var frame: PackedByteArray
	if secure:
		size = buffer.decode_u32(0)
		if size == 0 or size > NetProto.MAX_MESSAGE_SIZE:
			return {"status": "corrupt"}
		if buffer.size() - NetProto.HEADER_SIZE < size:
			return {"status": "need_more"}
		frame = buffer.slice(NetProto.HEADER_SIZE, NetProto.HEADER_SIZE + size)
		client["buffer"] = buffer.slice(NetProto.HEADER_SIZE + size)
	else:
		var first4 := NetSecurity.stream_mix(NetSecurity.get_psk_key(), buffer.slice(0, 4))
		size = first4.decode_u32(0)
		if size == 0 or size > NetProto.MAX_MESSAGE_SIZE:
			return {"status": "corrupt"}
		var total := NetProto.HEADER_SIZE + size
		if buffer.size() < total:
			return {"status": "need_more"}
		var raw_frame := buffer.slice(0, total)
		frame = NetSecurity.stream_mix(NetSecurity.get_psk_key(), raw_frame).slice(NetProto.HEADER_SIZE, total)
		client["buffer"] = buffer.slice(total)
	return {"status": "ok", "frame": frame}


func _handle_frame(id: int, frame: PackedByteArray) -> void:
	var client: Dictionary = _clients[id]
	if client["secure"]:
		var keys: Dictionary = client["recv_keys"]
		var packet := NetProto.decode_secure(frame, keys["key"], keys["iv"], keys["hmac"])
		if packet.is_empty():
			_drop_client(id, "authenticated packet invalid")
			return
		_handle_secure(id, packet)
	else:
		var parsed: Variant = JSON.parse_string(frame.get_string_from_utf8())
		if not (parsed is Dictionary):
			_drop_client(id, "invalid pre-handshake frame")
			return
		_handle_plain(id, parsed)


func _handle_plain(id: int, msg: Dictionary) -> void:
	var client: Dictionary = _clients[id]
	if bool(client.get("secure", false)):
		return
	var type := str(msg.get("type", ""))
	if type != "hello":
		_drop_client(id, "malformed handshake")
		return
	# The client proves PSK knowledge by framing an obfuscated message correctly.
	var nonce_hex := str(msg.get("nonce", ""))
	var client_nonce := nonce_hex.hex_decode()
	if client_nonce.size() != 32:
		_drop_client(id, "bad handshake nonce")
		return
	var server_nonce := _crypto.generate_random_bytes(32)
	var keys := NetSecurity.derive_session_keys(NetSecurity.get_psk_key(), client_nonce, server_nonce)
	client["secure"] = true
	# Server RECEIVES on c2s (from client) and SENDS on s2c (to client).
	client["recv_keys"] = keys["c2s"]
	client["send_keys"] = keys["s2c"]
	client["counter"] = 0
	client["seen_max"] = -1
	_send_plain(id, {
		"type": "handshake_ok",
		"nonce": server_nonce.hex_encode(),
		"proto": NetSecurity.PROTOCOL_VERSION,
	})
	print("[ServerCore] Client #%d completed secure handshake" % id)


func _handle_secure(id: int, packet: Dictionary) -> void:
	var client: Dictionary = _clients[id]
	var msg: Dictionary = packet["msg"]
	var counter: int = packet["counter"]
	# Anti-replay: reject counters that are not strictly increasing per session.
	if counter <= int(client.get("seen_max", -1)):
		_drop_client(id, "replayed packet")
		return
	client["seen_max"] = counter
	var type := str(msg.get("type", ""))

	match type:
		"ping":
			client["last_seen"] = Time.get_ticks_msec()
			_send(id, {"type": "pong"})
		"register":
			_handle_register(id, msg)
		"login":
			_handle_login(id, msg)
		"resume":
			_handle_resume(id, msg)
		"logout":
			_logout_client(id)
		"list_rooms":
			if _require_auth(id): _send_room_list(id)
		"host_room":
			if _require_auth(id): _handle_host_room(id, msg)
		"join_room":
			if _require_auth(id): _handle_join_room(id, msg)
		"leave_room":
			if _require_auth(id): _handle_leave_room(id, true)
		"chat":
			if _require_auth(id): _handle_chat(id, msg)
		"start_game":
			if _require_auth(id): _handle_start_game(id)
		_:
			_send(id, {"type": "error", "code": "unknown_type", "message": "Unknown request"})


func _require_auth(id: int) -> bool:
	var client: Dictionary = _clients.get(id, {})
	if client.is_empty() or not bool(client.get("authenticated", false)):
		_send(id, {"type": "error", "code": "not_authenticated", "message": "Log in first"})
		return false
	return true


func _handle_register(id: int, msg: Dictionary) -> void:
	var client: Dictionary = _clients[id]
	if client["authenticated"]:
		_send(id, {"type": "error", "code": "already_authenticated", "message": "Already logged in"})
		return
	var outcome := _accounts.register(str(msg.get("username", "")), str(msg.get("password", "")))
	if not bool(outcome["ok"]):
		_send(id, {"type": "error", "code": "register_failed", "message": str(outcome["error"])})
		return
	var username := str(msg.get("username", "")).to_lower()
	print("[ServerCore] Registered new account '%s'" % username)
	_send(id, {"type": "registered_ok", "username": username})


func _handle_login(id: int, msg: Dictionary) -> void:
	var client: Dictionary = _clients[id]
	if client["authenticated"]:
		_send(id, {"type": "error", "code": "already_authenticated", "message": "Already logged in"})
		return
	var raw_name := str(msg.get("username", ""))
	if not _accounts.verify(raw_name, str(msg.get("password", ""))):
		_send(id, {"type": "error", "code": "invalid_credentials", "message": "Wrong username or password"})
		return
	var username := raw_name.to_lower()
	_kick_duplicate_sessions(id, username)
	var token := _issue_session_token(id, username)
	_accounts.touch_last_login(username)
	_authenticate(id, username, token)


func _handle_resume(id: int, msg: Dictionary) -> void:
	var client: Dictionary = _clients[id]
	if client["authenticated"]:
		_send(id, {"type": "error", "code": "already_authenticated", "message": "Already logged in"})
		return
	var token := str(msg.get("token", ""))
	if not _validate_session_token(token):
		_send(id, {"type": "error", "code": "session_expired", "message": "Session expired, log in again"})
		return
	var username := str(_sessions[token]["username"])
	# Rotate the token on every resume: old token becomes invalid.
	_sessions.erase(token)
	_kick_duplicate_sessions(id, username)
	var new_token := _issue_session_token(id, username)
	_authenticate(id, username, new_token)


func _issue_session_token(id: int, username: String) -> String:
	var token := _crypto.generate_random_bytes(TOKEN_BYTES).hex_encode()
	_sessions[token] = {
		"username": username,
		"expires": Time.get_unix_time_from_system() + SESSION_TTL_SEC,
	}
	return token


func _validate_session_token(token: String) -> bool:
	if not _sessions.has(token):
		return false
	var record: Dictionary = _sessions[token]
	return Time.get_unix_time_from_system() < float(record.get("expires", 0))


func _expire_sessions() -> void:
	var now := Time.get_unix_time_from_system()
	var expired: Array = []
	for token: String in _sessions.keys():
		if now > float(_sessions[token].get("expires", 0)):
			expired.append(token)
	for token: String in expired:
		_sessions.erase(token)


func _authenticate(id: int, username: String, token: String) -> void:
	var client: Dictionary = _clients[id]
	client["authenticated"] = true
	client["username"] = username
	print("[ServerCore] Client #%d authenticated as '%s'" % [id, username])
	_send(id, {"type": "login_ok", "token": token, "username": username})
	_send_room_list(id)
	_broadcast_system_chat("%s came online" % username)


func _kick_duplicate_sessions(new_id: int, username: String) -> void:
	for id: int in _clients.keys():
		var other: Dictionary = _clients[id]
		if id != new_id and bool(other.get("authenticated", false)) and str(other["username"]) == username:
			_leave_room_internal(other)
			_send(id, {"type": "kicked", "reason": "Signed in from another location"})
			_drop_client(id, "duplicate login")


func _logout_client(id: int) -> void:
	_send(id, {"type": "logout_ok"})
	_drop_client(id, "logout")


func _handle_host_room(id: int, msg: Dictionary) -> void:
	if _rooms.size() >= MAX_ROOMS:
		_send(id, {"type": "error", "code": "server_full", "message": "Server is full, try again later"})
		return
	_handle_leave_room(id, false)
	var room_name := NetProto.sanitize_text(msg.get("name", ""), 32)
	if room_name.is_empty():
		room_name = "%s's game" % _clients[id]["username"]
	var max_players := clampi(int(msg.get("max_players", 4)), MIN_PLAYERS, MAX_PLAYERS)
	var room_id := _next_room_id
	_next_room_id += 1
	var username := str(_clients[id]["username"])
	_rooms[room_id] = {
		"id": room_id,
		"name": room_name,
		"host": username,
		"max_players": max_players,
		"players": [username],
	}
	_clients[id]["room_id"] = room_id
	print("[ServerCore] '%s' hosted room #%d '%s'" % [username, room_id, room_name])
	_send_room_state(id)
	_broadcast_room_list()


func _handle_join_room(id: int, msg: Dictionary) -> void:
	_handle_leave_room(id, false)
	var room_id := int(msg.get("room_id", -1))
	var room: Dictionary = _rooms.get(room_id, {})
	if room.is_empty():
		_send(id, {"type": "error", "code": "room_not_found", "message": "That game no longer exists"})
		return
	var username := str(_clients[id]["username"])
	var players: Array = room["players"]
	if players.size() >= int(room["max_players"]):
		_send(id, {"type": "error", "code": "room_full", "message": "Game is full"})
		return
	players.append(username)
	_clients[id]["room_id"] = room_id
	print("[ServerCore] '%s' joined room #%d" % [username, room_id])
	_send_room_state(id)
	_send_to_room(room_id, {"type": "player_joined", "player": username}, id)
	_broadcast_room_list()


func _handle_leave_room(id: int, notify_self: bool) -> void:
	if _leave_room_internal(_clients[id]) and notify_self:
		_send(id, {"type": "left_room"})


func _leave_room_internal(client: Dictionary) -> bool:
	var room_id := int(client.get("room_id", -1))
	if room_id < 0 or not _rooms.has(room_id):
		client["room_id"] = -1
		return false
	var room: Dictionary = _rooms[room_id]
	var username := str(client["username"])
	room["players"].erase(username)
	client["room_id"] = -1
	if room["players"].is_empty():
		_rooms.erase(room_id)
		print("[ServerCore] Room #%d closed" % room_id)
	else:
		if str(room["host"]) == username:
			room["host"] = str(room["players"][0])
			_send_to_room(room_id, {"type": "host_changed", "host": str(room["host"])})
		_send_to_room(room_id, {"type": "player_left", "player": username})
	_broadcast_room_list()
	return true


func _handle_chat(id: int, msg: Dictionary) -> void:
	var text := NetProto.sanitize_text(msg.get("text", ""), MAX_CHAT_LENGTH)
	if text.is_empty():
		return
	var room_id := int(_clients[id].get("room_id", -1))
	if room_id < 0:
		_send(id, {"type": "error", "code": "not_in_room", "message": "Join a game to chat"})
		return
	_send_to_room(room_id, {"type": "chat", "from": str(_clients[id]["username"]), "text": text})


func _handle_start_game(id: int) -> void:
	var room_id := int(_clients[id].get("room_id", -1))
	if room_id < 0 or not _rooms.has(room_id):
		_send(id, {"type": "error", "code": "not_in_room", "message": "You are not in a game"})
		return
	var room: Dictionary = _rooms[room_id]
	if str(room["host"]) != str(_clients[id]["username"]):
		_send(id, {"type": "error", "code": "not_host", "message": "Only the host can start the game"})
		return
	var seed_value := randi()
	print("[ServerCore] Host '%s' started room #%d" % [str(room["host"]), room_id])
	_send_to_room(room_id, {"type": "game_starting", "seed": seed_value, "players": room["players"], "host": str(room["host"])})


func _send_room_list(id: int) -> void:
	var rooms: Array = []
	for room_id: int in _rooms.keys():
		var room: Dictionary = _rooms[room_id]
		rooms.append({
			"id": room_id,
			"name": str(room["name"]),
			"host": str(room["host"]),
			"player_count": room["players"].size(),
			"max_players": int(room["max_players"]),
		})
	rooms.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["id"]) < int(b["id"]))
	_send(id, {"type": "room_list", "rooms": rooms})


func _broadcast_room_list() -> void:
	for id: int in _clients.keys():
		if bool(_clients[id].get("authenticated", false)):
			_send_room_list(id)


func _send_room_state(id: int) -> void:
	var room_id := int(_clients[id].get("room_id", -1))
	if room_id < 0 or not _rooms.has(room_id):
		return
	var room: Dictionary = _rooms[room_id]
	_send(id, {
		"type": "joined_room",
		"room": {
			"id": room_id,
			"name": str(room["name"]),
			"host": str(room["host"]),
			"max_players": int(room["max_players"]),
			"players": room["players"],
		},
	})


func _send_to_room(room_id: int, msg: Dictionary, exclude_id: int = -1) -> void:
	for id: int in _clients.keys():
		if id != exclude_id and int(_clients[id].get("room_id", -1)) == room_id:
			_send(id, msg)


func _broadcast_system_chat(text: String) -> void:
	for id: int in _clients.keys():
		if bool(_clients[id].get("authenticated", false)) and int(_clients[id].get("room_id", -1)) < 0:
			_send(id, {"type": "lobby_chat", "from": "", "text": text})


func _send(id: int, msg: Dictionary) -> void:
	var client: Dictionary = _clients.get(id, {})
	if client.is_empty():
		return
	if not bool(client.get("secure", false)):
		return
	var keys: Dictionary = client["send_keys"]
	if keys.is_empty():
		return
	var counter := int(client["counter"]) + 1
	client["counter"] = counter
	var packet := NetProto.encode_secure(msg, keys["key"], keys["iv"], keys["hmac"], counter)
	var socket: StreamPeerTCP = client["socket"]
	if socket.get_status() == StreamPeerTCP.STATUS_CONNECTED:
		socket.put_data(NetProto.pack_frame(packet))


func _send_plain(id: int, msg: Dictionary) -> void:
	var client: Dictionary = _clients.get(id, {})
	if client.is_empty():
		return
	var socket: StreamPeerTCP = client["socket"]
	if socket.get_status() == StreamPeerTCP.STATUS_CONNECTED:
		socket.put_data(NetProto.encode(msg, NetSecurity.get_psk_key()))


func _drop_client(id: int, reason: String) -> void:
	var client: Dictionary = _clients.get(id, {})
	if client.is_empty():
		return
	if bool(client.get("authenticated", false)):
		_leave_room_internal(client)
	var username := str(client.get("username", ""))
	_clients.erase(id)
	if not username.is_empty():
		print("[ServerCore] Client #%d ('%s') dropped: %s" % [id, username, reason])
		_broadcast_system_chat("%s went offline" % username)
	else:
		print("[ServerCore] Client #%d dropped: %s" % [id, reason])
	var socket: StreamPeerTCP = client["socket"]
	socket.disconnect_from_host()


func _sweep_silent_clients() -> void:
	var now := Time.get_ticks_msec()
	for id: int in _clients.keys():
		var client: Dictionary = _clients[id]
		if bool(client.get("secure", false)):
			if now - int(client["last_seen"]) > SILENCE_TIMEOUT_MSEC:
				_drop_client(id, "heartbeat timeout")
		elif now - int(client["created"]) > HANDSHAKE_TIMEOUT_MSEC:
			_drop_client(id, "handshake timeout")
