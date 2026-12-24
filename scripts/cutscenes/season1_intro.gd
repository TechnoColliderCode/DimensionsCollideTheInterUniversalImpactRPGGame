extends Control

const LINES: Array[String] = [
	"In the beginning, there was balance.",
	"",
	"Countless universes existed side by side, each bound to its own reality, its own laws, its own heroes.",
	"They were never meant to meet.",
	"",
	"Worlds of courage...",
	"Worlds of magic...",
	"Worlds of speed...",
	"Worlds of light...",
	"",
	"All separated by an invisible boundary known only as the Dimensional Veil.",
	"",
	"For ages, that veil remained untouched.",
	"",
	"Until... something changed.",
	"",
	"A force beyond understanding, beyond time, began to awaken.",
	"",
	"It did not create.",
	"",
	"It did not protect.",
	"",
	"It sought only one thing...",
	"",
	"**Control.**",
	"",
	"The boundaries between worlds began to weaken.",
	"Small at first, barely noticeable.",
	"",
	"A flicker in the sky.",
	"A voice where none should be.",
	"A presence... that did not belong.",
	"",
	"Then... the fractures began.",
	"",
	"Rifts tore open across reality itself, pulling fragments of entire worlds into one another.",
	"Land became unfamiliar.",
	"Time became unstable.",
	"And heroes found themselves in places they had never known.",
	"",
	"Some would rise to protect what remained.",
	"",
	"Others would fall to the chaos.",
	"",
	"And somewhere beyond the collapsing dimensions...",
	"",
	"**the one responsible watched.**",
	"",
	"Waiting.",
	"",
	"As the universes collided...",
	"As order turned into chaos...",
	"",
	"A new reality was being forged.",
	"",
	"One that would either unite all worlds...",
	"",
	"**or erase them forever.**",
	"",
	"This is where the story begins.",
]

## Animated blue spiral background (frames from Prolouge Backgrounds/blue-spiral.gif).
const BG_DIR: String = "res://Prolouge Backgrounds/blue-spiral_frames/"
const BG_FRAME_COUNT: int = 18
const BG_FPS: float = 20.0

const SCROLL_SPEED: float = 30.0
const FAST_FORWARD_MULTIPLIER: float = 3.0

@onready var _narration: RichTextLabel = %Narration
@onready var _black_fade: ColorRect = %BlackFade
@onready var _skip_label: Label = %SkipLabel
@onready var _music: AudioStreamPlayer = $Music
@onready var _background: TextureRect = $Background

var _finished := false
var _scrolling := false
var _scroll_y := 0.0
var _content_height := 0.0
var _fade_tween: Tween
var _bg_frames: Array[Texture2D] = []
var _bg_time: float = 0.0
var _bg_index: int = 0


func _ready() -> void:
	if _music.stream is AudioStreamMP3:
		_music.stream.loop = true
	_music.play()
	for i in range(1, BG_FRAME_COUNT + 1):
		var tex: Texture2D = load("%sframe_%02d.png" % [BG_DIR, i])
		if tex != null:
			_bg_frames.append(tex)
	if _bg_frames.size() > 0:
		_background.texture = _bg_frames[0]
	_black_fade.modulate.a = 1.0
	_narration.bbcode_enabled = true
	_narration.scroll_following = false
	_narration.fit_content = true
	_narration.vertical_alignment = 0
	_narration.text = _build_text()
	await get_tree().process_frame
	_content_height = _narration.size.y
	_scroll_y = get_viewport_rect().size.y
	_apply_scroll()
	_fade_tween = create_tween()
	_fade_tween.tween_property(_black_fade, "modulate:a", 0.0, 1.5)
	_fade_tween.tween_callback(_start_scroll)


func _build_text() -> String:
	var parts: PackedStringArray = []
	for line in LINES:
		var display := line
		if display.begins_with("**") and display.ends_with("**"):
			display = "[b]" + display.trim_prefix("**").trim_suffix("**") + "[/b]"
		parts.append(display)
	return "\n".join(parts)


func _apply_scroll() -> void:
	_narration.offset_top = _scroll_y
	_narration.offset_bottom = _scroll_y + _content_height


func _update_background(delta: float) -> void:
	if _bg_frames.size() < 2:
		return
	_bg_time += delta
	var step: float = 1.0 / BG_FPS
	while _bg_time >= step:
		_bg_time -= step
		_bg_index = (_bg_index + 1) % _bg_frames.size()
		_background.texture = _bg_frames[_bg_index]


func _start_scroll() -> void:
	_scrolling = true


func _process(delta: float) -> void:
	_update_background(delta)
	if not _scrolling or _finished:
		return
	var speed := SCROLL_SPEED
	if Input.is_action_pressed("confirm") or Input.is_action_pressed("dash"):
		speed *= FAST_FORWARD_MULTIPLIER
	_scroll_y -= speed * delta
	_apply_scroll()
	if _scroll_y + _content_height <= 0.0:
		_end_cutscene()


func _unhandled_input(event: InputEvent) -> void:
	if _finished:
		return
	if event.is_action_pressed("cancel"):
		_end_cutscene()


func _end_cutscene() -> void:
	if _finished:
		return
	_finished = true
	_scrolling = false
	if _fade_tween and _fade_tween.is_valid():
		_fade_tween.kill()
	var tween := create_tween()
	tween.tween_property(_black_fade, "modulate:a", 1.0, 1.2)
	tween.parallel().tween_property(_music, "volume_db", -40.0, 1.2)
	tween.tween_callback(func() -> void:
		get_tree().change_scene_to_file("res://scenes/levels/level_1.tscn")
	)
