class_name AccountStore

const ACCOUNTS_PATH := "user://online/accounts.json"
const PASSWORD_ITERATIONS := 210000
const USERNAME_PATTERN := "^[A-Za-z0-9_]{3,20}$"
const MIN_PASSWORD_LENGTH := 8

var _accounts: Dictionary = {}
var _name_regex: RegEx


func _init() -> void:
	_name_regex = RegEx.new()
	_name_regex.compile(USERNAME_PATTERN)
	DirAccess.make_dir_recursive_absolute(ACCOUNTS_PATH.get_base_dir())
	_load()


func register(username: String, password: String) -> Dictionary:
	if not _name_regex.search(username):
		return {"ok": false, "error": "Username must be 3-20 characters (letters, numbers, underscore)"}
	if password.length() < MIN_PASSWORD_LENGTH:
		return {"ok": false, "error": "Password must be at least %d characters" % MIN_PASSWORD_LENGTH}
	username = username.to_lower()
	if _accounts.has(username):
		return {"ok": false, "error": "Username already taken"}
	var salt := NetSecurity.random_bytes(32).hex_encode()
	var iterations := PASSWORD_ITERATIONS
	_accounts[username] = {
		"algo": "pbkdf2-hmac-sha256",
		"iterations": iterations,
		"salt": salt,
		"hash": _hash_password(password, salt, iterations),
		"created": Time.get_datetime_string_from_system(),
		"last_login": "",
	}
	_save()
	return {"ok": true}


func verify(username: String, password: String) -> bool:
	var record: Dictionary = _accounts.get(username.to_lower(), {})
	if record.is_empty():
		return false
	var iterations := int(record.get("iterations", PASSWORD_ITERATIONS))
	var computed := _hash_password(password, str(record.get("salt", "")), iterations)
	var stored := str(record.get("hash", ""))
	# Constant-time comparison to resist timing-based enumeration.
	return NetSecurity.constant_time_compare(
		computed.to_utf8_buffer(),
		stored.to_utf8_buffer())


func touch_last_login(username: String) -> void:
	var key := username.to_lower()
	if _accounts.has(key):
		_accounts[key]["last_login"] = Time.get_datetime_string_from_system()
		_save()


func count() -> int:
	return _accounts.size()


func _hash_password(password: String, salt_hex: String, iterations: int) -> String:
	var dk := NetSecurity.pbkdf2(
		password.to_utf8_buffer(),
		salt_hex.hex_decode(),
		iterations,
		32)
	return dk.hex_encode()


func _load() -> void:
	if not FileAccess.file_exists(ACCOUNTS_PATH):
		return
	var file := FileAccess.open(ACCOUNTS_PATH, FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if parsed is Dictionary:
		_accounts = parsed


func _save() -> void:
	var file := FileAccess.open(ACCOUNTS_PATH, FileAccess.WRITE)
	if file == null:
		push_error("[AccountStore] Cannot write %s" % ACCOUNTS_PATH)
		return
	file.store_string(JSON.stringify(_accounts, "\t"))
	file.close()
