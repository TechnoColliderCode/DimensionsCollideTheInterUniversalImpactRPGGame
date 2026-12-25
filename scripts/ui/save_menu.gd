extends Control

@onready var _slot_panel: PanelContainer = %SlotPanel
@onready var _slot_title: Label = %SlotTitle
@onready var _slot_info: Label = %SlotInfo
@onready var _slot_status: Label = %SlotStatus
@onready var _file_label: Label = %FileLabel
@onready var _left_arrow: Button = %LeftArrow
@onready var _right_arrow: Button = %RightArrow
@onready var _delete_button: Button = %DeleteButton
@onready var _return_button: Button = %ReturnButton
@onready var _mode_label: Label = %ModeLabel
@onready var _black_fade: ColorRect = %BlackFade
@onready var _music: AudioStreamPlayer = $Music

var _transitioning := false
var _mode: String = "new_game"
var _current_slot: int = 1
const MAX_SLOTS := 3


func _ready() -> void:
	_setup_video_background()
	_black_fade.modulate.a = 1.0
	_mode = SaveManager.save_menu_mode
	if _mode == "new_game":
		_mode_label.text = "NEW GAME"
	elif _mode == "save":
		_mode_label.text = "SAVE"
	else:
		_mode_label.text = "CONTINUE"
	_left_arrow.pressed.connect(_on_left_pressed)
	_right_arrow.pressed.connect(_on_right_pressed)
	_delete_button.pressed.connect(_on_delete_pressed)
	_return_button.pressed.connect(_on_return_pressed)
	_slot_panel.gui_input.connect(_on_slot_clicked)
	_update_display()
	_transitioning = true
	await get_tree().process_frame
	_fade_from_black()
	_left_arrow.grab_focus()
	get_tree().create_timer(0.5).timeout.connect(func(): _transitioning = false)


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
	if _transitioning:
		return
	if event.is_action_pressed("ui_left"):
		_on_left_pressed()
		SFX.play_cursor()
	elif event.is_action_pressed("ui_right"):
		_on_right_pressed()
		SFX.play_cursor()
	elif event.is_action_pressed("ui_accept"):
		SFX.play_ok()
		_on_slot_clicked(null)
	elif event.is_action_pressed("cancel"):
		SFX.play_cancel()
		_on_return_pressed()


func _on_left_pressed() -> void:
	_current_slot -= 1
	if _current_slot < 1:
		_current_slot = MAX_SLOTS
	_animate_switch()


func _on_right_pressed() -> void:
	_current_slot += 1
	if _current_slot > MAX_SLOTS:
		_current_slot = 1
	_animate_switch()


func _animate_switch() -> void:
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(_slot_panel, "scale", Vector2(0.9, 0.9), 0.1)
	tween.tween_callback(_update_display)
	tween.tween_property(_slot_panel, "scale", Vector2(1.0, 1.0), 0.15)


func _update_display() -> void:
	_file_label.text = "File %d" % _current_slot
	_delete_button.visible = _mode != "save"
	var data := SaveManager.get_slot_info(_current_slot)
	var has_save := not data.is_empty()
	if has_save:
		var player_name: String = data.get("player_name", "Unknown")
		var chapter: String = data.get("chapter", "???")
		var playtime: int = data.get("playtime", 0)
		var timestamp: String = data.get("timestamp", "")
		var hours := playtime / 3600
		var minutes := (playtime % 3600) / 60
		var seconds := playtime % 60
		_slot_title.text = player_name
		_slot_info.text = "Chapter %s\nTime: %02d:%02d:%02d\n%s" % [chapter, hours, minutes, seconds, timestamp]
		_slot_status.text = ""
		_delete_button.disabled = false
		_delete_button.modulate = Color.WHITE
	else:
		if _mode == "new_game":
			_slot_title.text = "NEW GAME"
			_slot_info.text = "Start a new adventure"
			_slot_status.text = ""
			_delete_button.disabled = true
			_delete_button.modulate = Color(0.5, 0.5, 0.5, 0.5)
		else:
			_slot_title.text = "— EMPTY —"
			_slot_info.text = "Save your game here" if _mode == "save" else "No save data"
			_slot_status.text = ""
			_delete_button.disabled = true
			_delete_button.modulate = Color(0.5, 0.5, 0.5, 0.5)


func _on_slot_clicked(_event: InputEvent) -> void:
	if _transitioning:
		return
	var data := SaveManager.get_slot_info(_current_slot)
	if _mode == "new_game":
		_transitioning = true
		if not data.is_empty():
			SaveManager.delete_save(_current_slot)
		var new_data := {
			"player_name": "Player",
			"chapter": "1",
			"playtime": 0,
			"location": "starting_area"
		}
		SaveManager.save_game(_current_slot, new_data)
		_fade_to_black(func() -> void:
			get_tree().change_scene_to_file("res://scenes/ui/season_select.tscn"))
	elif _mode == "save":
		_transitioning = true
		var save_data: Dictionary = data.duplicate()
		if save_data.is_empty():
			save_data = {
				"player_name": "Player",
				"chapter": "1",
				"playtime": 0,
				"location": "starting_area"
			}
		SaveManager.save_game(_current_slot, save_data)
		_mode_label.text = "SAVED!"
		_slot_status.text = "Saved to File %d" % _current_slot
		_fade_to_black(func() -> void:
			get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn"))
	else:
		if not data.is_empty():
			_transitioning = true
			SaveManager.load_game(_current_slot)
			_fade_to_black(func() -> void:
				print("[SaveMenu] Loaded game from slot %d" % _current_slot))


func _on_delete_pressed() -> void:
	if _transitioning:
		return
	var data := SaveManager.get_slot_info(_current_slot)
	if data.is_empty():
		return
	SaveManager.delete_save(_current_slot)
	_update_display()


func _on_return_pressed() -> void:
	if _transitioning:
		return
	_transitioning = true
	var dest: String = "res://scenes/ui/main_menu.tscn" if _mode == "save" else "res://scenes/ui/story_menu.tscn"
	_fade_to_black(func() -> void:
		get_tree().change_scene_to_file(dest))


func _fade_to_black(callback: Callable) -> void:
	var fade := create_tween()
	fade.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	fade.tween_property(_black_fade, "modulate:a", 1.0, 0.5)
	fade.parallel().tween_property(_music, "volume_db", -40.0, 0.5)
	fade.tween_callback(callback)


func _fade_from_black() -> void:
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(_black_fade, "modulate:a", 0.0, 0.6)
