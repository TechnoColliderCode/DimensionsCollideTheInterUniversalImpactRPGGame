extends Control

signal new_game_requested
signal online_requested
signal settings_requested
signal level_editor_requested
signal credits_requested
signal roster_requested
signal gallery_requested
signal quit_requested

const HOVER_COLOR := Color(0.3, 1.0, 0.5, 1.0)
const DEFAULT_COLOR := Color(1, 1, 1, 1)

@onready var _story_button: Button = %StoryModeButton
@onready var _online_button: Button = %OnlineModeButton
@onready var _settings_button: Button = %SettingsButton
@onready var _editor_button: Button = %LevelEditorButton
@onready var _credits_button: Button = %CreditsButton
@onready var _roster_button: Button = %RosterButton
@onready var _gallery_button: Button = %GalleryButton
@onready var _back_button: Button = %BackButton
@onready var _close_button: Button = %CloseButton
@onready var _tooltip_label: Label = %TooltipLabel
@onready var _black_fade: ColorRect = %BlackFade
@onready var _music: AudioStreamPlayer = $Music

var _transitioning := false
var _hover_tweens: Dictionary = {}
var _all_menu_buttons: Array[Button] = []


func _ready() -> void:
	_setup_video_background()
	_black_fade.modulate.a = 1.0
	_all_menu_buttons = [_story_button, _online_button, _settings_button, _editor_button, _credits_button, _roster_button, _gallery_button]
	_story_button.pressed.connect(_on_story_pressed)
	_online_button.pressed.connect(_on_online_pressed)
	_settings_button.pressed.connect(_on_settings_pressed)
	_editor_button.pressed.connect(_on_editor_pressed)
	_credits_button.pressed.connect(_on_credits_pressed)
	_roster_button.pressed.connect(_on_roster_pressed)
	_gallery_button.pressed.connect(_on_gallery_pressed)
	_back_button.pressed.connect(_on_back_pressed)
	_close_button.pressed.connect(_on_close_pressed)
	_story_button.mouse_entered.connect(func(): _on_button_hover(_story_button, "STORY MODE"); SFX.play_cursor())
	_online_button.mouse_entered.connect(func(): _on_button_hover(_online_button, "ONLINE MODE"); SFX.play_cursor())
	_settings_button.mouse_entered.connect(func(): _on_button_hover(_settings_button, "SETTINGS"); SFX.play_cursor())
	_editor_button.mouse_entered.connect(func(): _on_button_hover(_editor_button, "LEVEL EDITOR"); SFX.play_cursor())
	_credits_button.mouse_entered.connect(func(): _on_button_hover(_credits_button, "CREDITS"); SFX.play_cursor())
	_roster_button.mouse_entered.connect(func(): _on_button_hover(_roster_button, "CHARACTER ROSTER"); SFX.play_cursor())
	_gallery_button.mouse_entered.connect(func(): _on_button_hover(_gallery_button, "GALLERY"); SFX.play_cursor())
	_setup_button_exits()
	for btn: Button in _all_menu_buttons:
		btn.focus_entered.connect(func(): SFX.play_cursor())
	_transitioning = true
	await get_tree().process_frame
	_fade_from_black()
	_story_button.grab_focus()
	get_tree().create_timer(0.6).timeout.connect(func(): _transitioning = false)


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


func _setup_button_exits() -> void:
	for btn: Button in _all_menu_buttons:
		btn.mouse_exited.connect(func(): _on_button_exit(btn))


func _on_button_hover(button: Button, tooltip: String) -> void:
	_tooltip_label.text = tooltip
	if _hover_tweens.has(button):
		_hover_tweens[button].kill()
	var tween := create_tween().set_parallel()
	tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(button, "scale", Vector2(1.15, 1.15), 0.2)
	tween.tween_property(button, "modulate", HOVER_COLOR, 0.2)
	_hover_tweens[button] = tween


func _on_button_exit(button: Button) -> void:
	_tooltip_label.text = ""
	if _hover_tweens.has(button):
		_hover_tweens[button].kill()
	var tween := create_tween().set_parallel()
	tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(button, "scale", Vector2(1.0, 1.0), 0.15)
	tween.tween_property(button, "modulate", DEFAULT_COLOR, 0.15)
	_hover_tweens[button] = tween


func _on_story_pressed() -> void:
	if _transitioning:
		return
	_transitioning = true
	SFX.play_ok()
	new_game_requested.emit()
	var fade := create_tween()
	fade.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	fade.tween_property(_black_fade, "modulate:a", 1.0, 0.5)
	fade.parallel().tween_property(_music, "volume_db", -40.0, 0.5)
	fade.tween_callback(func() -> void:
		get_tree().change_scene_to_file("res://scenes/ui/story_menu.tscn"))


func _on_online_pressed() -> void:
	if _transitioning:
		return
	_transitioning = true
	SFX.play_ok()
	online_requested.emit()
	var fade := create_tween()
	fade.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	fade.tween_property(_black_fade, "modulate:a", 1.0, 0.5)
	fade.parallel().tween_property(_music, "volume_db", -40.0, 0.5)
	fade.tween_callback(func() -> void:
		get_tree().change_scene_to_file("res://scenes/ui/login_screen.tscn"))


func _on_settings_pressed() -> void:
	SFX.play_ok()
	settings_requested.emit()
	print("[MainMenu] Settings selected")


func _on_editor_pressed() -> void:
	SFX.play_ok()
	level_editor_requested.emit()
	print("[MainMenu] Level Editor selected")


func _on_credits_pressed() -> void:
	SFX.play_ok()
	credits_requested.emit()
	print("[MainMenu] Credits selected")


func _on_roster_pressed() -> void:
	SFX.play_ok()
	roster_requested.emit()
	print("[MainMenu] Character Roster selected")


func _on_gallery_pressed() -> void:
	SFX.play_ok()
	gallery_requested.emit()
	print("[MainMenu] Gallery selected")


func _on_back_pressed() -> void:
	if _transitioning:
		return
	_transitioning = true
	SFX.play_cancel()
	var fade := create_tween()
	fade.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	fade.tween_property(_black_fade, "modulate:a", 1.0, 0.5)
	fade.parallel().tween_property(_music, "volume_db", -40.0, 0.5)
	fade.tween_callback(func() -> void:
		get_tree().change_scene_to_file("res://scenes/ui/title_screen.tscn"))


func _on_close_pressed() -> void:
	quit_requested.emit()
	get_tree().quit()


func _fade_from_black() -> void:
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(_black_fade, "modulate:a", 0.0, 0.6)
