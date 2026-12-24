extends Control

@onready var _portal_bg: TextureRect = %PortalBackground
@onready var _season_title: Label = %SeasonTitle
@onready var _season_subtitle: Label = %SeasonSubtitle
@onready var _black_fade: ColorRect = %BlackFade
@onready var _start_game: Label = %StartGame
@onready var _exit: Label = %Exit
@onready var _menu_cursor: Sprite2D = %MenuCursor

const FRAME_DIR := "res://assets/backgrounds/season1_title/frames/"
const FRAME_COUNT := 44
const FPS := 10.0

var _frame_textures: Array[Texture2D] = []
var _current_frame := 0
var _frame_accum := 0.0
var _menu_index := 0
var _menu_items: Array[Label] = []
var _transitioning := false


func _ready() -> void:
	_load_frames()
	_menu_items = [_start_game, _exit]
	_update_menu_cursor()
	_black_fade.modulate.a = 1.0
	_fade_from_black()


func _load_frames() -> void:
	for i in FRAME_COUNT:
		var path := FRAME_DIR + "frame_%03d.png" % (i + 1)
		var tex = load(path)
		if tex is Texture2D:
			_frame_textures.append(tex)
	if _frame_textures.size() > 0:
		_portal_bg.texture = _frame_textures[0]


func _process(delta: float) -> void:
	if _frame_textures.is_empty():
		return
	_frame_accum += delta
	var frame_duration := 1.0 / FPS
	if _frame_accum >= frame_duration:
		_frame_accum -= frame_duration
		_current_frame = (_current_frame + 1) % _frame_textures.size()
		_portal_bg.texture = _frame_textures[_current_frame]


func _fade_from_black() -> void:
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(_black_fade, "modulate:a", 0.0, 0.6)


func _unhandled_input(event: InputEvent) -> void:
	if _transitioning:
		return
	if event.is_action_pressed("ui_up"):
		_menu_index = (_menu_index - 1 + _menu_items.size()) % _menu_items.size()
		_update_menu_cursor()
		SFX.play_cursor()
	elif event.is_action_pressed("ui_down"):
		_menu_index = (_menu_index + 1) % _menu_items.size()
		_update_menu_cursor()
		SFX.play_cursor()
	elif event.is_action_pressed("ui_accept"):
		SFX.play_ok()
		_select_menu_item()


func _update_menu_cursor() -> void:
	for i in _menu_items.size():
		if i == _menu_index:
			_menu_items[i].add_theme_color_override("font_color", Color(1, 1, 1, 1))
		else:
			_menu_items[i].add_theme_color_override("font_color", Color(1, 1, 1, 0.5))
	_menu_cursor.position.y = _menu_items[_menu_index].position.y + 20


func _select_menu_item() -> void:
	_transitioning = true
	match _menu_index:
		0:
			print("[Season1Title] START GAME selected")
			_fade_to_black(func() -> void:
				get_tree().change_scene_to_file("res://scenes/cutscenes/season1_intro.tscn"))
		1:
			print("[Season1Title] EXIT selected")
			get_tree().quit()


func _fade_to_black(callback: Callable) -> void:
	var fade := create_tween()
	fade.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	fade.tween_property(_black_fade, "modulate:a", 1.0, 0.5)
	fade.tween_callback(callback)
