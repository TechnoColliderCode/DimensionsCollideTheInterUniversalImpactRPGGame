extends Node

signal server_connecting(address: String)
signal server_connected
signal server_connect_failed(reason: String)
signal server_disconnected
signal login_ok(profile: Dictionary)
signal registered_ok(username: String)
signal auth_error(message: String)
signal room_list_updated(rooms: Array)
signal room_joined(room: Dictionary)
signal room_left
signal player_joined_room(player: String)
signal player_left_room(player: String)
signal host_changed(host: String)
signal chat_received(from: String, text: String)
signal kicked(reason: String)
signal game_starting(payload: Dictionary)

const SESSION_PATH := "user://online/net_session.bin"
const HEARTBEAT_INTERVAL := 10.0
const CONNECT_TIMEOUT_MSEC := 8000
const HANDSHAKE_TIMEOUT_MSEC := 8000

enum AuthTarget { NONE, LOGIN, REGISTER, RESUME }

var username: String = ""
var current_room: Dictionary = {}

var _socket: StreamPeerTCP
var _buffer := PackedByteArray()
var _connected := false
var _authenticated := false
var _secure := false
var _auth_target: AuthTarget = AuthTarget.NONE
var _pending_credentials: Dictionary = {}
var _connect_started_msec := 0
var _last_address := ""
var _heartbeat_accum := 0.0
var _handshake_started_msec := 0
var _send_keys: Dictionary = {}
var _recv_keys: Dictionary = {}
var _out_counter := 0
var _recv_cursor := 0
var _handshake_client_nonce := PackedByteArray()
var _saved_session: Dictionary = {}


func _ready() -> void:
	_apply_psk_override()
	DirAccess.make_dir_recursive_absolute(SESSION_PATH.get_base_dir())
	_load_session()


# Allow operators to override the shared PSK per-launch (e.g. "--psk=<secret>") so the
# client can match the server. Falls back to the compiled default.
func _apply_psk_override() -> void:
	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args()
	for arg: String in args:
		if arg.begins_with("--psk="):
			var secret := arg.trim_prefix("--psk=").strip_edges()
			if not secret.is_empty():
				NetSecurity.set_psk(secret)
				print("[NetClient] PSK override applied")
			return


func _process(delta: float) -> void:
	if _socket == null:
		return
	_socket.poll()
	var status := _socket.get_status()
	match status:
		StreamPeerTCP.STATUS_CONNECTED:
			if not _connected:
				_connected = true
				print("[NetClient] Connected to %s" % _last_address)
				server_connected.emit()
				_handshake_started_msec = Time.get_ticks_msec()
				_send_hello()
			if _secure:
				var available := _socket.get_available_bytes()
				if available > 0:
					var result: Array = _socket.get_data(available)
					if result[0] != OK:
						handle_unexpected_disconnect("read error")
						return
					_buffer.append_array(result[1])
					if _buffer.size() > (1 << 21):
						handle_unexpected_disconnect("buffer overflow")
						return
					_consume_secure_frames()
				if _connected:
					_heartbeat_accum += delta
					if _heartbeat_accum >= HEARTBEAT_INTERVAL:
						_heartbeat_accum = 0.0
						_send({"type": "ping"})
			else:
				if Time.get_ticks_msec() - _handshake_started_msec > HANDSHAKE_TIMEOUT_MSEC:
					reset_connection_state()
					server_disconnected.emit()
				var available := _socket.get_available_bytes()
				if available > 0:
					var result: Array = _socket.get_data(available)
					if result[0] != OK:
						handle_unexpected_disconnect("read error")
						return
					_buffer.append_array(result[1])
					if _buffer.size() > (1 << 21):
						handle_unexpected_disconnect("buffer overflow")
						return
					_consume_handshake_buffer()
		StreamPeerTCP.STATUS_CONNECTING:
			if Time.get_ticks_msec() - _connect_started_msec > CONNECT_TIMEOUT_MSEC:
				reset_connection_state()
				server_connect_failed.emit("Connection timed out")
		_:
			var was_connected := _connected
			reset_connection_state()
			if was_connected:
				server_disconnected.emit()
			else:
				server_connect_failed.emit("Could not reach server")


## Send the pre-handshake obfuscated hello carrying our random nonce.
func _send_hello() -> void:
	_handshake_client_nonce = NetSecurity.random_bytes(32)
	_socket.put_data(NetProto.encode({"type": "hello", "nonce": _handshake_client_nonce.hex_encode()}, NetSecurity.get_psk_key()))


func _consume_handshake_buffer() -> void:
	if _secure:
		return
	while _buffer.size() >= NetProto.HEADER_SIZE:
		var first4 := NetSecurity.stream_mix(NetSecurity.get_psk_key(), _buffer.slice(0, 4))
		var size := first4.decode_u32(0)
		if size == 0 or size > NetProto.MAX_MESSAGE_SIZE:
			handle_unexpected_disconnect("protocol violation")
			return
		var total := NetProto.HEADER_SIZE + size
		if _buffer.size() < total:
			return
		var raw_frame := _buffer.slice(0, total)
		var payload := NetSecurity.stream_mix(NetSecurity.get_psk_key(), raw_frame).slice(NetProto.HEADER_SIZE, total)
		_buffer = _buffer.slice(total)
		var parsed: Variant = JSON.parse_string(payload.get_string_from_utf8())
		if not (parsed is Dictionary):
			handle_unexpected_disconnect("invalid handshake frame")
			return
		var msg: Dictionary = parsed
		if str(msg.get("type", "")) == "handshake_ok":
			var server_nonce_hex := str(msg.get("nonce", ""))
			var server_nonce := server_nonce_hex.hex_decode()
			if server_nonce.size() != 32:
				handle_unexpected_disconnect("bad handshake nonce")
				return
			_finalize_handshake(server_nonce)
			return


func _finalize_handshake(server_nonce: PackedByteArray) -> void:
	var keys := NetSecurity.derive_session_keys(
		NetSecurity.get_psk_key(),
		_handshake_client_nonce,
		server_nonce)
	# Client SENDS on c2s and RECEIVES on s2c.
	_send_keys = keys["c2s"]
	_recv_keys = keys["s2c"]
	_out_counter = 0
	_recv_cursor = 0
	_secure = true
	print("[NetClient] Secure session established")
	_flush_pending_auth()


func connect_to_server(host: String, port: int) -> void:
	disconnect_from_server()
	_last_address = "%s:%d" % [host, port]
	_connect_started_msec = Time.get_ticks_msec()
	server_connecting.emit(_last_address)
	_socket = StreamPeerTCP.new()
	_socket.connect_to_host(host, port)


func disconnect_from_server() -> void:
	if _socket != null:
		_socket.disconnect_from_host()
	reset_connection_state()


func handle_unexpected_disconnect(reason: String) -> void:
	print("[NetClient] Disconnected: %s" % reason)
	reset_connection_state()
	server_disconnected.emit()


func reset_connection_state() -> void:
	_socket = null
	_buffer = PackedByteArray()
	_connected = false
	_secure = false
	_authenticated = false
	_auth_target = AuthTarget.NONE
	_pending_credentials = {}
	current_room = {}
	_send_keys = {}
	_recv_keys = {}
	_out_counter = 0
	_recv_cursor = 0


func is_connected_to_server() -> bool:
	return _connected


func is_authenticated() -> bool:
	return _authenticated


func get_saved_session() -> Dictionary:
	return _saved_session.duplicate()


func clear_saved_session() -> void:
	_saved_session = {}
	_erase_session_file()


func register_account(username_value: String, password: String) -> bool:
	return queue_auth(AuthTarget.REGISTER, {"username": username_value.strip_edges().to_lower(), "password": password})


func login(username_value: String, password: String) -> bool:
	return queue_auth(AuthTarget.LOGIN, {"username": username_value.strip_edges().to_lower(), "password": password})


func resume_session(token: String) -> bool:
	return queue_auth(AuthTarget.RESUME, {"token": token})


func queue_auth(target: AuthTarget, credentials: Dictionary) -> bool:
	if _socket == null:
		return false
	if _connected and _secure:
		_flush_one(target, credentials)
	else:
		_auth_target = target
		_pending_credentials = credentials
	return true


func _flush_pending_auth() -> void:
	if _auth_target == AuthTarget.NONE:
		return
	var target := _auth_target
	var credentials := _pending_credentials
	_auth_target = AuthTarget.NONE
	_pending_credentials = {}
	_flush_one(target, credentials)


func _flush_one(target: AuthTarget, credentials: Dictionary) -> void:
	match target:
		AuthTarget.LOGIN:
			_send({"type": "login", "username": credentials.get("username", ""), "password": credentials.get("password", "")})
		AuthTarget.REGISTER:
			_send({"type": "register", "username": credentials.get("username", ""), "password": credentials.get("password", "")})
		AuthTarget.RESUME:
			_send({"type": "resume", "token": credentials.get("token", "")})


func logout() -> void:
	if _connected and _secure:
		_send({"type": "logout"})
	clear_saved_session()
	username = ""
	disconnect_from_server()


func request_room_list() -> void:
	_send({"type": "list_rooms"})


func host_game(room_name: String, max_players: int) -> void:
	_send({"type": "host_room", "name": room_name, "max_players": max_players})


func join_game(room_id: int) -> void:
	_send({"type": "join_room", "room_id": room_id})


func leave_game() -> void:
	_send({"type": "leave_room"})


func send_chat(text: String) -> void:
	_send({"type": "chat", "text": text})


func start_match() -> void:
	_send({"type": "start_game"})


func _consume_secure_frames() -> void:
	while true:
		var frame_result := _read_secure_frame()
		if frame_result.get("status", "") == "need_more":
			return
		if frame_result.get("status", "") == "corrupt":
			handle_unexpected_disconnect("protocol violation")
			return
		var packet: PackedByteArray = frame_result["frame"]
		var decoded := NetProto.decode_secure(packet, _recv_keys["key"], _recv_keys["iv"], _recv_keys["hmac"])
		if decoded.is_empty():
			handle_unexpected_disconnect("invalid secure packet")
			return
		# Anti-replay: server counters must be strictly increasing.
		var counter: int = decoded["counter"]
		if counter <= _recv_cursor:
			handle_unexpected_disconnect("replayed packet")
			return
		_recv_cursor = counter
		_dispatch(decoded["msg"])


func _read_secure_frame() -> Dictionary:
	if _buffer.size() < NetProto.HEADER_SIZE:
		return {"status": "need_more"}
	var size := _buffer.decode_u32(0)
	if size == 0 or size > NetProto.MAX_MESSAGE_SIZE:
		return {"status": "corrupt"}
	if _buffer.size() - NetProto.HEADER_SIZE < size:
		return {"status": "need_more"}
	var frame := _buffer.slice(NetProto.HEADER_SIZE, NetProto.HEADER_SIZE + size)
	_buffer = _buffer.slice(NetProto.HEADER_SIZE + size)
	return {"status": "ok", "frame": frame}


func _dispatch(msg: Dictionary) -> void:
	var type := str(msg.get("type", ""))
	match type:
		"pong":
			pass
		"login_ok":
			_authenticated = true
			username = str(msg.get("username", ""))
			_save_session(str(msg.get("token", "")))
			login_ok.emit({"username": username})
		"registered_ok":
			registered_ok.emit(str(msg.get("username", "")))
		"kicked":
			clear_saved_session()
			reset_connection_state()
			kicked.emit(str(msg.get("reason", "")))
		"error":
			if str(msg.get("code", "")) == "session_expired":
				clear_saved_session()
			auth_error.emit(str(msg.get("message", "Server error")))
		"room_list":
			room_list_updated.emit(msg.get("rooms", []))
		"joined_room":
			current_room = msg.get("room", {})
			room_joined.emit(current_room.duplicate(true))
		"left_room":
			current_room = {}
			room_left.emit()
		"player_joined":
			_add_player_to_room(str(msg.get("player", "")))
			player_joined_room.emit(str(msg.get("player", "")))
		"player_left":
			_remove_player_from_room(str(msg.get("player", "")))
			player_left_room.emit(str(msg.get("player", "")))
		"host_changed":
			current_room["host"] = str(msg.get("host", ""))
			host_changed.emit(str(msg.get("host", "")))
		"chat", "lobby_chat":
			chat_received.emit(str(msg.get("from", "")), str(msg.get("text", "")))
		"game_starting":
			game_starting.emit(msg)
		_:
			print("[NetClient] Unhandled message type: %s" % type)


func _add_player_to_room(player: String) -> void:
	if current_room.is_empty():
		return
	var players: Array = current_room.get("players", [])
	if not players.has(player):
		players.append(player)


func _remove_player_from_room(player: String) -> void:
	if current_room.is_empty():
		return
	current_room.get("players", []).erase(player)
	if current_room["players"].is_empty():
		current_room = {}
		room_left.emit()


func _send(msg: Dictionary) -> bool:
	if _socket == null or not _connected or not _secure or _send_keys.is_empty():
		return false
	_out_counter += 1
	var packet := NetProto.encode_secure(msg, _send_keys["key"], _send_keys["iv"], _send_keys["hmac"], _out_counter)
	_socket.put_data(NetProto.pack_frame(packet))
	return true


## Pre-handshake outgoing hello. Uses the obfuscated (pre-key) frame format.
func _save_session(token: String) -> void:
	if token.is_empty():
		return
	_saved_session = {"token": token, "username": username}
	var file := FileAccess.open(SESSION_PATH, FileAccess.WRITE)
	if file == null:
		return
	# Obfuscate the token on disk so a plain file read doesn't expose it.
	var plain := JSON.stringify(_saved_session, "\t").to_utf8_buffer()
	file.store_buffer(NetSecurity.stream_mix(NetSecurity.get_psk_key(), plain))
	file.close()


func _load_session() -> void:
	if not FileAccess.file_exists(SESSION_PATH):
		return
	var file := FileAccess.open(SESSION_PATH, FileAccess.READ)
	if file == null:
		return
	var raw: PackedByteArray = file.get_buffer(file.get_length())
	file.close()
	var plain := NetSecurity.stream_mix(NetSecurity.get_psk_key(), raw)
	var parsed: Variant = JSON.parse_string(plain.get_string_from_utf8())
	if parsed is Dictionary:
		_saved_session = parsed


func _erase_session_file() -> void:
	if FileAccess.file_exists(SESSION_PATH):
		DirAccess.remove_absolute(SESSION_PATH)
