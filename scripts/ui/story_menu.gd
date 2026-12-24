extends Control

signal new_game_selected
signal continue_selected
signal back_requested

@onready var _new_game_button: Button = %NewGameButton
@onready var _continue_button: Button = %ContinueButton
@onready var _back_button: Button = %BackButton
@onready var _black_fade: ColorRect = %BlackFade

var _transitioning := false


func _ready() -> void:
	_setup_video_background()
	_black_fade.modulate.a = 1.0
	_new_game_button.pressed.connect(_on_new_game_pressed)
	_continue_button.pressed.connect(_on_continue_pressed)
	_back_button.pressed.connect(_on_back_pressed)
	_new_game_button.mouse_entered.connect(func(): _new_game_button.modulate = Color(0.3, 1.0, 0.5); SFX.play_cursor())
	_continue_button.mouse_entered.connect(func(): _continue_button.modulate = Color(0.3, 1.0, 0.5); SFX.play_cursor())
	_new_game_button.mouse_exited.connect(func(): _new_game_button.modulate = Color.WHITE)
	_continue_button.mouse_exited.connect(func(): _continue_button.modulate = Color.WHITE)
	_new_game_button.focus_entered.connect(func(): SFX.play_cursor())
	_continue_button.focus_entered.connect(func(): SFX.play_cursor())
	_back_button.focus_entered.connect(func(): SFX.play_cursor())
	_transitioning = true
	await get_tree().process_frame
	_fade_from_black()
	_new_game_button.grab_focus()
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


func _on_new_game_pressed() -> void:
	if _transitioning:
		return
	_transitioning = true
	SFX.play_ok()
	new_game_selected.emit()
	SaveManager.save_menu_mode = "new_game"
	_fade_to_black(func() -> void:
		get_tree().change_scene_to_file("res://scenes/ui/save_menu.tscn"))


func _on_continue_pressed() -> void:
	if _transitioning:
		return
	_transitioning = true
	SFX.play_ok()
	continue_selected.emit()
	SaveManager.save_menu_mode = "continue"
	_fade_to_black(func() -> void:
		get_tree().change_scene_to_file("res://scenes/ui/save_menu.tscn"))


func _on_back_pressed() -> void:
	if _transitioning:
		return
	_transitioning = true
	SFX.play_cancel()
	back_requested.emit()
	_fade_to_black(func() -> void:
		get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn"))


func _fade_to_black(callback: Callable) -> void:
	var fade := create_tween()
	fade.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	fade.tween_property(_black_fade, "modulate:a", 1.0, 0.5)
	fade.tween_callback(callback)


func _fade_from_black() -> void:
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(_black_fade, "modulate:a", 0.0, 0.6)
