extends Control

const CHAT_HISTORY_LIMIT := 100

@onready var _room_label: Label = %RoomLabel
@onready var _host_label: Label = %HostLabel
@onready var _player_list: ItemList = %PlayerList
@onready var _chat_log: RichTextLabel = %ChatLog
@onready var _chat_edit: LineEdit = %ChatEdit
@onready var _send_button: Button = %SendButton
@onready var _start_button: Button = %StartButton
@onready var _leave_button: Button = %LeaveButton
@onready var _status_label: Label = %StatusLabel
@onready var _black_fade: ColorRect = %BlackFade
@onready var _music: AudioStreamPlayer = $Music

var _transitioning := false


func _ready() -> void:
	_setup_video_background()
	_black_fade.modulate.a = 1.0
	if NetClient.current_room.is_empty():
		get_tree().change_scene_to_file.call_deferred("res://scenes/ui/online_menu.tscn")
		return
	var room := NetClient.current_room
	_room_label.text = str(room.get("name", "Unnamed Game"))
	_host_label.text = "HOST: %s" % str(room.get("host", "?")).to_upper()
	for player: String in room.get("players", []):
		_player_list.add_item(player)
	_start_button.visible = NetClient.username == str(room.get("host", ""))
	_chat_edit.text_submitted.connect(func(_t: String): _on_send_pressed())
	_send_button.pressed.connect(_on_send_pressed)
	_start_button.pressed.connect(_on_start_pressed)
	_leave_button.pressed.connect(_on_leave_pressed)
	NetClient.player_joined_room.connect(_on_player_joined)
	NetClient.player_left_room.connect(_on_player_left)
	NetClient.host_changed.connect(_on_host_changed)
	NetClient.chat_received.connect(_on_chat_received)
	NetClient.game_starting.connect(_on_game_starting)
	NetClient.server_disconnected.connect(_on_disconnected)
	NetClient.kicked.connect(_on_kicked)
	set_status("")
	_transitioning = true
	await get_tree().process_frame
	_fade_from_black()
	get_tree().create_timer(0.5).timeout.connect(func(): _transitioning = false)


func _exit_tree() -> void:
	if NetClient.player_joined_room.is_connected(_on_player_joined):
		NetClient.player_joined_room.disconnect(_on_player_joined)
	if NetClient.player_left_room.is_connected(_on_player_left):
		NetClient.player_left_room.disconnect(_on_player_left)
	if NetClient.host_changed.is_connected(_on_host_changed):
		NetClient.host_changed.disconnect(_on_host_changed)
	if NetClient.chat_received.is_connected(_on_chat_received):
		NetClient.chat_received.disconnect(_on_chat_received)
	if NetClient.game_starting.is_connected(_on_game_starting):
		NetClient.game_starting.disconnect(_on_game_starting)
	if NetClient.server_disconnected.is_connected(_on_disconnected):
		NetClient.server_disconnected.disconnect(_on_disconnected)
	if NetClient.kicked.is_connected(_on_kicked):
		NetClient.kicked.disconnect(_on_kicked)


func _input(event: InputEvent) -> void:
	if _transitioning:
		return
	if event.is_action_pressed("ui_cancel") and _chat_edit.has_focus():
		_chat_edit.release_focus()
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if _transitioning:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_T and not _chat_edit.has_focus() and _chat_edit.editable:
			_chat_edit.grab_focus()
			get_viewport().set_input_as_handled()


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


func set_status(text: String, is_error: bool = false) -> void:
	_status_label.text = text
	_status_label.modulate = Color(1.0, 0.45, 0.45) if is_error else Color(0.55, 1.0, 0.65)


func _append_chat(from: String, text: String) -> void:
	var line := "[i]%s[/i]" % text if from.is_empty() else "[b]%s:[/b] %s" % [from, text]
	_chat_log.append_text(line + "\n")
	while _chat_log.get_paragraph_count() > CHAT_HISTORY_LIMIT:
		_chat_log.remove_line(0)


func _on_player_joined(player: String) -> void:
	_player_list.add_item(player)
	_append_chat("", "%s joined the game" % player)


func _on_player_left(player: String) -> void:
	for i in _player_list.item_count:
		if _player_list.get_item_text(i) == player:
			_player_list.remove_item(i)
			break
	_append_chat("", "%s left the game" % player)


func _on_host_changed(host: String) -> void:
	_host_label.text = "HOST: %s" % host.to_upper()
	_start_button.visible = NetClient.username == host
	_append_chat("", "%s is now the host" % host)


func _on_chat_received(from: String, text: String) -> void:
	_append_chat(from, text)


func _on_send_pressed() -> void:
	if _transitioning:
		return
	var text := _chat_edit.text.strip_edges().substr(0, 200)
	if text.is_empty():
		return
	_chat_edit.clear()
	NetClient.send_chat(text)


func _on_start_pressed() -> void:
	if _transitioning:
		return
	NetClient.start_match()


func _on_game_starting(payload: Dictionary) -> void:
	print("[OnlineLobby] Match starting with seed %s" % payload.get("seed", 0))
	set_status("Match starting soon...")
	_start_button.disabled = true
	_leave_button.disabled = true
	_chat_edit.editable = false
	_send_button.disabled = true


func _on_leave_pressed() -> void:
	if _transitioning:
		return
	_transitioning = true
	NetClient.leave_game()
	var fade := create_tween()
	fade.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	fade.tween_property(_black_fade, "modulate:a", 1.0, 0.5)
	fade.parallel().tween_property(_music, "volume_db", -40.0, 0.5)
	fade.tween_callback(func() -> void:
		NetClient.current_room = {}
		get_tree().change_scene_to_file("res://scenes/ui/online_menu.tscn"))


func _on_disconnected() -> void:
	if _transitioning:
		return
	_transitioning = true
	get_tree().change_scene_to_file("res://scenes/ui/login_screen.tscn")


func _on_kicked(reason: String) -> void:
	if _transitioning:
		return
	push_warning("[OnlineLobby] Kicked: %s" % reason)
	_transitioning = true
	get_tree().change_scene_to_file("res://scenes/ui/login_screen.tscn")


func _fade_from_black() -> void:
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(_black_fade, "modulate:a", 0.0, 0.6)
