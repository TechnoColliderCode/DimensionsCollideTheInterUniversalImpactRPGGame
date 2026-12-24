extends Control

@onready var _preview_texture: TextureRect = %PreviewTexture
@onready var _season_list: VBoxContainer = %SeasonList
@onready var _season_title: Label = %SeasonTitle
@onready var _season_desc: Label = %SeasonDesc
@onready var _save_button: Button = %SaveButton
@onready var _back_button: Button = %BackButton
@onready var _black_fade: ColorRect = %BlackFade
@onready var _music: AudioStreamPlayer = $Music

var _transitioning := false
var _current_index: int = 0
var _season_items: Array[Label] = []

var _season_scenes: Array[String] = [
	"res://scenes/ui/season1_title.tscn",
	"res://scenes/battle/battle_scene.tscn", # Season 2 - Battle Test
	"", # Season 3
	"", # Season 4
	"", # Season 5
]

var _seasons: Array[Dictionary] = [
	{
		"name": "SEASON 1",
		"subtitle": "The Dimensional Rift",
		"description": "When dimensions begin to collide, heroes from different worlds must unite.",
		"preview": null
	},
	{
		"name": "SEASON 2",
		"subtitle": "Shattered Alliances",
		"description": "Trust is tested as old friends become enemies across fractured realities.",
		"preview": null
	},
	{
		"name": "SEASON 3",
		"subtitle": "The Convergence",
		"description": "All worlds merge into one. The final battle for every universe begins.",
		"preview": null
	},
	{
		"name": "SEASON 4",
		"subtitle": "Echoes of the Void",
		"description": "A darkness stirs beyond dimensions, threatening to erase all timelines.",
		"preview": null
	},
	{
		"name": "SEASON 5",
		"subtitle": "Final Reckoning",
		"description": "Every hero, every world, one last stand against oblivion.",
		"preview": null
	}
]


func _ready() -> void:
	_setup_video_background()
	_black_fade.modulate.a = 1.0
	_save_button.pressed.connect(_on_save_pressed)
	_back_button.pressed.connect(_on_back_pressed)
	_build_season_list()
	_select_season(0)
	_transitioning = true
	await get_tree().process_frame
	_fade_from_black()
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
	if event.is_action_pressed("ui_up"):
		_navigate(-1)
	elif event.is_action_pressed("ui_down"):
		_navigate(1)
	elif event.is_action_pressed("ui_accept"):
		_on_save_pressed()
	elif event.is_action_pressed("cancel"):
		_on_back_pressed()


func _build_season_list() -> void:
	for i in _seasons.size():
		var item := Label.new()
		item.text = _seasons[i]["name"]
		item.horizontal_alignment = 1
		item.add_theme_font_size_override("font_size", 20)
		item.add_theme_color_override("font_color", Color(1, 1, 1, 0.5))
		item.custom_minimum_size = Vector2(0, 40)
		_season_list.add_child(item)
		_season_items.append(item)


func _navigate(direction: int) -> void:
	_current_index += direction
	if _current_index < 0:
		_current_index = _seasons.size() - 1
	elif _current_index >= _seasons.size():
		_current_index = 0
	SFX.play_cursor()
	_select_season(_current_index)


func _select_season(index: int) -> void:
	_current_index = index
	for i in _season_items.size():
		if i == index:
			_season_items[i].add_theme_color_override("font_color", Color(0.3, 1.0, 0.5))
			_season_items[i].add_theme_font_size_override("font_size", 24)
		else:
			_season_items[i].add_theme_color_override("font_color", Color(1, 1, 1, 0.5))
			_season_items[i].add_theme_font_size_override("font_size", 20)
	_season_title.text = _seasons[index]["name"]
	_season_desc.text = _seasons[index]["subtitle"] + "\n\n" + _seasons[index]["description"]
	if _seasons[index]["preview"] != null:
		_preview_texture.texture = _seasons[index]["preview"]
	else:
		_preview_texture.texture = null


func _on_save_pressed() -> void:
	if _transitioning:
		return
	_transitioning = true
	SFX.play_ok()
	var scene_path := _season_scenes[_current_index]
	print("[SeasonSelect] Selected: %s" % _seasons[_current_index]["name"])
	_fade_to_black(func() -> void:
		if not scene_path.is_empty():
			get_tree().change_scene_to_file(scene_path)
		else:
			get_tree().change_scene_to_file("res://scenes/test/test_scene.tscn"))


func _on_back_pressed() -> void:
	if _transitioning:
		return
	_transitioning = true
	SFX.play_cancel()
	_fade_to_black(func() -> void:
		get_tree().change_scene_to_file("res://scenes/ui/save_menu.tscn"))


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
