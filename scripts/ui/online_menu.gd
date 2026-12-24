extends Control

const ROOM_REFRESH_INTERVAL := 5.0

@onready var _user_label: Label = %UserLabel
@onready var _host_button: Button = %HostButton
@onready var _browse_button: Button = %BrowseButton
@onready var _logout_button: Button = %LogoutButton
@onready var _back_button: Button = %BackButton
@onready var _context_title: Label = %ContextTitle
@onready var _host_view: VBoxContainer = %HostView
@onready var _browse_view: VBoxContainer = %BrowseView
@onready var _room_name_edit: LineEdit = %RoomNameEdit
@onready var _players_spin: SpinBox = %PlayersSpin
@onready var _host_confirm: Button = %HostConfirmButton
@onready var _host_status: Label = %HostStatus
@onready var _refresh_button: Button = %RefreshButton
@onready var _join_button: Button = %JoinButton
@onready var _room_list: ItemList = %RoomList
@onready var _browse_status: Label = %BrowseStatus
@onready var _black_fade: ColorRect = %BlackFade
@onready var _music: AudioStreamPlayer = $Music

var _transitioning := false


func _ready() -> void:
	_setup_video_background()
	_black_fade.modulate.a = 1.0
	_user_label.text = "SIGNED IN AS %s" % NetClient.username.to_upper()
	_host_button.pressed.connect(func(): _switch_view("host"))
	_browse_button.pressed.connect(func(): _switch_view("browse"))
	_logout_button.pressed.connect(_on_logout_pressed)
	_back_button.pressed.connect(_on_back_pressed)
	_host_confirm.pressed.connect(_on_host_confirm)
	_refresh_button.pressed.connect(_refresh_rooms)
	_join_button.pressed.connect(_on_join_selected)
	_join_button.disabled = true
	_room_list.item_selected.connect(func(_i: int): _join_button.disabled = false)
	_room_list.item_activated.connect(func(_i: int): _on_join_selected())
	_players_spin.min_value = ServerCore.MIN_PLAYERS
	_players_spin.max_value = ServerCore.MAX_PLAYERS
	_players_spin.value = 4
	NetClient.room_list_updated.connect(_on_room_list_updated)
	NetClient.room_joined.connect(_on_room_joined)
	NetClient.auth_error.connect(_on_server_message)
	NetClient.server_disconnected.connect(_on_disconnected)
	NetClient.kicked.connect(_on_kicked)
	var refresh_timer := Timer.new()
	refresh_timer.wait_time = ROOM_REFRESH_INTERVAL
	refresh_timer.autostart = true
	refresh_timer.timeout.connect(_refresh_rooms)
	add_child(refresh_timer)
	_switch_view("browse")
	set_status("", _browse_status)
	_transitioning = true
	await get_tree().process_frame
	_fade_from_black()
	get_tree().create_timer(0.5).timeout.connect(func(): _transitioning = false)


func _exit_tree() -> void:
	NetClient.room_list_updated.disconnect(_on_room_list_updated)
	NetClient.room_joined.disconnect(_on_room_joined)
	NetClient.auth_error.disconnect(_on_server_message)
	NetClient.server_disconnected.disconnect(_on_disconnected)
	NetClient.kicked.disconnect(_on_kicked)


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
		_on_back_pressed()


func _switch_view(view: String) -> void:
	if _transitioning:
		return
	var host_active := view == "host"
	_context_title.text = "HOST A GAME" if host_active else "GAME BROWSER"
	_host_view.visible = host_active
	_browse_view.visible = not host_active
	_host_button.disabled = host_active
	_browse_button.disabled = not host_active
	if not host_active:
		_refresh_rooms()
	else:
		_room_name_edit.grab_focus()


func set_status(text: String, label: Label, is_error: bool = false) -> void:
	label.text = text
	label.modulate = Color(1.0, 0.45, 0.45) if is_error else Color(0.55, 1.0, 0.65)


func _on_room_list_updated(rooms: Array) -> void:
	var selected_id := _selected_room_id()
	_room_list.clear()
	for room: Dictionary in rooms:
		var summary := "#%d  %s  [%d/%d]  host: %s" % [
			int(room.get("id", 0)),
			str(room.get("name", "?")),
			int(room.get("player_count", 0)),
			int(room.get("max_players", 4)),
			str(room.get("host", "?")),
		]
		var index := _room_list.add_item(summary)
		_room_list.set_item_metadata(index, int(room.get("id", -1)))
		_room_list.set_item_disabled(index, int(room.get("player_count", 0)) >= int(room.get("max_players", 4)))
	_join_button.disabled = true
	if selected_id >= 0:
		for i in _room_list.item_count:
			if int(_room_list.get_item_metadata(i)) == selected_id and not _room_list.is_item_disabled(i):
				_room_list.select(i)
				_join_button.disabled = false
				break
	if rooms.is_empty():
		set_status("No open games right now. Host one!", _browse_status)


func _selected_room_id() -> int:
	var selected := _room_list.get_selected_items()
	if selected.is_empty():
		return -1
	return int(_room_list.get_item_metadata(selected[0]))


func _on_join_selected() -> void:
	if _transitioning:
		return
	var room_id := _selected_room_id()
	if room_id < 0:
		return
	set_status("Joining #%d..." % room_id, _browse_status)
	NetClient.join_game(room_id)
	get_tree().create_timer(8.0).timeout.connect(func() -> void:
		if not _transitioning:
			set_status("Server did not respond", _browse_status, true))


func _on_host_confirm() -> void:
	if _transitioning:
		return
	var room_name := _room_name_edit.text.strip_edges().substr(0, 32)
	set_status("Creating game...", _host_status)
	NetClient.host_game(room_name, int(_players_spin.value))
	get_tree().create_timer(8.0).timeout.connect(func() -> void:
		if not _transitioning:
			set_status("Server did not respond", _host_status, true))


func _refresh_rooms() -> void:
	if NetClient.is_authenticated():
		NetClient.request_room_list()


func _on_room_joined(room: Dictionary) -> void:
	if _transitioning:
		return
	print("[OnlineMenu] Joined room '%s'" % room.get("name", "?"))
	_transition_to("res://scenes/ui/online_lobby.tscn")


func _on_server_message(message: String) -> void:
	if _host_view.visible:
		set_status(message, _host_status, true)
	else:
		set_status(message, _browse_status, true)


func _on_disconnected() -> void:
	if _transitioning:
		return
	print("[OnlineMenu] Lost server connection")
	_transition_to("res://scenes/ui/login_screen.tscn")


func _on_kicked(reason: String) -> void:
	if _transitioning:
		return
	push_warning("[OnlineMenu] Kicked: %s" % reason)
	_transition_to("res://scenes/ui/login_screen.tscn")


func _on_logout_pressed() -> void:
	if _transitioning:
		return
	NetClient.logout()
	_transition_to("res://scenes/ui/login_screen.tscn")


func _on_back_pressed() -> void:
	if _transitioning:
		return
	NetClient.logout()
	_transition_to("res://scenes/ui/main_menu.tscn")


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


func _fade_from_black() -> void:
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(_black_fade, "modulate:a", 0.0, 0.6)
