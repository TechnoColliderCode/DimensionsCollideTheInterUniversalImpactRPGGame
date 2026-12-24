extends Control

signal press_started

@export var next_scene: PackedScene
@export_range(0.3, 2.0, 0.1) var blink_interval := 0.6
@export_range(0.5, 4.0, 0.1) var title_fade_time := 1.4

@onready var _content: Control = %ContentArea
@onready var _logo: TextureRect = %Logo
@onready var _press_start: TextureRect = %PressStart
@onready var _black_fade: ColorRect = %BlackFade
@onready var _music: AudioStreamPlayer = $Music

var _transitioning := false
var _slow_blink_tween: Tween


func _ready() -> void:
	_setup_video_background()
	_black_fade.modulate.a = 0.0
	_content.modulate.a = 0.0
	_press_start.modulate.a = 0.0
	_logo.modulate.a = 0.0
	_play_title_intro()
	_start_press_start_blink()
	_press_start.gui_input.connect(_on_press_start_gui_input)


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
	if event.is_action_pressed("ui_accept") or (event is InputEventJoypadButton and event.pressed):
		_start_game()
	elif event is InputEventKey and event.pressed:
		_start_game()
	elif event is InputEventMouseButton and event.pressed:
		_start_game()


func _play_title_intro() -> void:
	var tween := create_tween().set_parallel()
	tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(_logo, "modulate:a", 1.0, title_fade_time)
	tween.tween_property(_content, "modulate:a", 1.0, title_fade_time).set_delay(0.1)
	tween.chain().tween_callback(_fade_in_press_start)


func _fade_in_press_start() -> void:
	create_tween().tween_property(_press_start, "modulate:a", 1.0, 0.4)


func _start_press_start_blink() -> void:
	_slow_blink_tween = create_tween().set_loops()
	_slow_blink_tween.tween_interval(title_fade_time + 0.4)
	_slow_blink_tween.tween_property(_press_start, "modulate:a", 0.0, blink_interval * 0.5)
	_slow_blink_tween.tween_property(_press_start, "modulate:a", 1.0, blink_interval * 0.5)


func _on_press_start_gui_input(event: InputEvent) -> void:
	if _transitioning:
		return
	if event.is_action_pressed("ui_accept") or (event is InputEventMouseButton and event.pressed):
		_start_game()


func _start_game() -> void:
	if _transitioning:
		return
	_transitioning = true
	SFX.play_press_start()
	press_started.emit()
	if _slow_blink_tween:
		_slow_blink_tween.kill()
	_fast_flash_and_transition()


func _fast_flash_and_transition() -> void:
	var flash := create_tween().set_loops(10)
	flash.tween_property(_press_start, "modulate:a", 0.0, 0.1)
	flash.tween_property(_press_start, "modulate:a", 1.0, 0.1)
	flash.tween_callback(func() -> void:
		_press_start.modulate.a = 1.0
		_fade_to_black())


func _fade_to_black() -> void:
	var fade := create_tween()
	fade.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	fade.tween_property(_black_fade, "modulate:a", 1.0, 0.6)
	fade.parallel().tween_property(_music, "volume_db", -40.0, 0.6)
	fade.tween_callback(func() -> void:
		if next_scene:
			get_tree().change_scene_to_packed(next_scene))
