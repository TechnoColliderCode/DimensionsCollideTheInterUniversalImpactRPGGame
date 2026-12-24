extends Control

const DEFAULT_ADDRESS := "127.0.0.1:7777"
const REQUEST_TIMEOUT_SEC := 12.0

@onready var _address_edit: LineEdit = %AddressEdit
@onready var _name_edit: LineEdit = %NameEdit
@onready var _pass_edit: LineEdit = %PassEdit
@onready var _login_button: Button = %LoginButton
@onready var _register_button: Button = %RegisterButton
@onready var _continue_button: Button = %ContinueButton
@onready var _back_button: Button = %BackButton
@onready var _status_label: Label = %StatusLabel
@onready var _black_fade: ColorRect = %BlackFade
@onready var _music: AudioStreamPlayer = $Music

var _transitioning := false
var _awaiting_response := false
var _timeout_timer: SceneTreeTimer


func _ready() -> void:
	_setup_video_background()
	_black_fade.modulate.a = 1.0
	var session := NetClient.get_saved_session()
	if session.has("username"):
		_name_edit.text = str(session["username"])
		_continue_button.text = "CONTINUE AS %s" % str(session["username"]).to_upper()
		_continue_button.visible = true
	else:
		_continue_button.visible = false
	_address_edit.text = DEFAULT_ADDRESS
	_login_button.pressed.connect(_on_login_pressed)
	_register_button.pressed.connect(_on_register_pressed)
	_continue_button.pressed.connect(_on_continue_pressed)
	_back_button.pressed.connect(_on_back_pressed)
	_name_edit.text_submitted.connect(func(_t: String): _on_login_pressed())
	_pass_edit.text_submitted.connect(func(_t: String): _on_login_pressed())
	NetClient.server_connected.connect(_on_server_connected)
	NetClient.server_connect_failed.connect(_on_connect_failed)
	NetClient.server_disconnected.connect(_on_disconnected)
	NetClient.login_ok.connect(_on_login_ok)
	NetClient.registered_ok.connect(_on_registered_ok)
	NetClient.auth_error.connect(_on_auth_error)
	set_status("")
	_transitioning = true
	await get_tree().process_frame
	_fade_from_black()
	_name_edit.grab_focus()
	get_tree().create_timer(0.5).timeout.connect(func(): _transitioning = false)


func _exit_tree() -> void:
	NetClient.server_connected.disconnect(_on_server_connected)
	NetClient.server_connect_failed.disconnect(_on_connect_failed)
	NetClient.server_disconnected.disconnect(_on_disconnected)
	NetClient.login_ok.disconnect(_on_login_ok)
	NetClient.registered_ok.disconnect(_on_registered_ok)
	NetClient.auth_error.disconnect(_on_auth_error)


func _setup_video_background() -> void:
	var video_player: VideoStreamPlayer = $BackgroundVideo
	if video_player == null:
		return
	var video_path := "res://assets/ui/title_bg.ogv"
	var stream = load(video_path)
	if stream is VideoStream:
		video_player.stream = stream
		video_player.play()
	else:
		video_player.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("cancel"):
		SFX.play_cancel()
		_on_back_pressed()


func set_status(text: String, is_error: bool = false) -> void:
	_status_label.text = text
	if is_error:
		_status_label.modulate = Color(1.0, 0.45, 0.45)
	elif text.is_empty():
		_status_label.modulate = Color(1, 1, 1, 0)
	else:
		_status_label.modulate = Color(0.55, 1.0, 0.65)


func _parse_address() -> Array:
	var raw := _address_edit.text.strip_edges()
	if raw.is_empty():
		raw = DEFAULT_ADDRESS
	var host := raw
	var port := ServerCore.DEFAULT_PORT
	var colon := raw.rfind(":")
	if colon >= 0:
		host = raw.substr(0, colon)
		port = raw.substr(colon + 1).to_int()
	if host.is_empty():
		host = "127.0.0.1"
	if port < 1 or port > 65535:
		port = ServerCore.DEFAULT_PORT
	return [host, port]


func _begin_auth(kind: String) -> void:
	if _transitioning or _awaiting_response:
		return
	var username_value := _name_edit.text.strip_edges()
	var password := _pass_edit.text
	if username_value.is_empty() or password.is_empty():
		set_status("Enter a username and password", true)
		return
	var address := _parse_address()
	NetClient.connect_to_server(address[0], address[1])
	_set_inputs_enabled(false)
	_awaiting_response = true
	if kind == "register":
		set_status("Connecting to %s:%d..." % [address[0], address[1]])
		NetClient.register_account(username_value, password)
	else:
		set_status("Connecting to %s:%d..." % [address[0], address[1]])
		NetClient.login(username_value, password)
	_timeout_timer = get_tree().create_timer(REQUEST_TIMEOUT_SEC)
	_timeout_timer.timeout.connect(_on_request_timeout)


func _begin_resume() -> void:
	if _transitioning or _awaiting_response:
		return
	var session := NetClient.get_saved_session()
	if not session.has("token"):
		return
	var address := _parse_address()
	NetClient.connect_to_server(address[0], address[1])
	_set_inputs_enabled(false)
	_awaiting_response = true
	set_status("Connecting to %s:%d..." % [address[0], address[1]])
	NetClient.resume_session(str(session["token"]))
	_timeout_timer = get_tree().create_timer(REQUEST_TIMEOUT_SEC)
	_timeout_timer.timeout.connect(_on_request_timeout)


func _finish_request() -> void:
	_awaiting_response = false
	if _timeout_timer != null and _timeout_timer.timeout.is_connected(_on_request_timeout):
		_timeout_timer.timeout.disconnect(_on_request_timeout)


func _set_inputs_enabled(enabled: bool) -> void:
	for edit: LineEdit in [_address_edit, _name_edit, _pass_edit]:
		edit.editable = enabled
	for button: Button in [_login_button, _register_button, _continue_button]:
		button.disabled = not enabled


func _on_login_pressed() -> void:
	SFX.play_ok()
	_begin_auth("login")


func _on_register_pressed() -> void:
	SFX.play_ok()
	_begin_auth("register")


func _on_continue_pressed() -> void:
	SFX.play_ok()
	_begin_resume()


func _on_server_connected() -> void:
	set_status("Authenticating...")


func _on_connect_failed(reason: String) -> void:
	_finish_request()
	_set_inputs_enabled(true)
	set_status(reason, true)


func _on_disconnected() -> void:
	if _awaiting_response:
		_finish_request()
		_set_inputs_enabled(true)
		set_status("Lost connection to server", true)


func _on_request_timeout() -> void:
	if not _awaiting_response:
		return
	_finish_request()
	NetClient.disconnect_from_server()
	_set_inputs_enabled(true)
	set_status("Server did not respond", true)


func _on_login_ok(profile: Dictionary) -> void:
	_finish_request()
	print("[LoginScreen] Authenticated as %s" % profile.get("username", "?"))
	set_status("Welcome, %s!" % profile.get("username", ""))
	_transition_to("res://scenes/ui/online_menu.tscn")


func _on_registered_ok(created_name: String) -> void:
	_finish_request()
	_set_inputs_enabled(true)
	_pass_edit.clear()
	set_status("Account '%s' created. Log in to continue." % created_name)


func _on_auth_error(message: String) -> void:
	_finish_request()
	_set_inputs_enabled(true)
	set_status(message, true)


func _transition_to(scene_path: String) -> void:
	if _transitioning:
		return
	_transitioning = true
	var fade := create_tween()
	fade.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	fade.tween_property(_black_fade, "modulate:a", 1.0, 0.5)
	fade.parallel().tween_property(_music, "volume_db", -40.0, 0.5)
	fade.tween_callback(func() -> void:
		get_tree().change_scene_to_file(scene_path))


func _on_back_pressed() -> void:
	if _transitioning:
		return
	NetClient.disconnect_from_server()
	_transition_to("res://scenes/ui/main_menu.tscn")


func _fade_from_black() -> void:
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(_black_fade, "modulate:a", 0.0, 0.6)
