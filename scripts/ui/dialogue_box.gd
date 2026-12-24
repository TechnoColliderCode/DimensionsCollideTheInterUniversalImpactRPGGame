extends Control

signal dialogue_finished
signal choice_selected(index: int)

@onready var _portrait: TextureRect = %Portrait
@onready var _name_label: Label = %NameLabel
@onready var _text_label: Label = %TextLabel
@onready var _continue_indicator: Label = %ContinueIndicator
@onready var _choice_box: VBoxContainer = %ChoiceBox
@onready var _choice1: Button = %Choice1
@onready var _choice2: Button = %Choice2
@onready var _panel: PanelContainer = %PanelContainer

## Face shown next to the text for each speaker (key = lower-case name).
const SPEAKER_FACES: Dictionary = {
	"mario": preload("res://assets/sprites/characters/mario/overworld/face/Actor1 (2).png"),
	"luigi": preload("res://assets/sprites/characters/luigi/overworld/face/Actor1 (2).png"),
}
const TYPEWRITER_SPEED: float = 30.0
const FAST_FORWARD_MULTIPLIER: float = 8.0
const HOLD_THRESHOLD: float = 0.3

var _dialogue_sequence: Array[Dictionary] = []
var _current_index: int = 0
var _is_typing: bool = false
var _is_holding: bool = false
var _hold_timer: float = 0.0
var _full_text: String = ""
var _visible_chars: float = 0.0
var _has_choices: bool = false
var _waiting_for_choice: bool = false
var _speed_multiplier: float = 1.0
var _default_panel_style: StyleBox = null
## Extra choice buttons for menus with more than 2 options (RM2k events).
var _extra_choices: Array[Button] = []


func _ready() -> void:
	_default_panel_style = _panel.get_theme_stylebox("panel")
	_choice1.pressed.connect(_on_choice1_pressed)
	_choice2.pressed.connect(_on_choice2_pressed)
	_continue_indicator.visible = false
	_choice_box.visible = false
	_update_accessibility()
	AccessibilityManager.setting_changed.connect(_on_accessibility_changed)


func _update_accessibility() -> void:
	if AccessibilityManager.high_contrast:
		_panel.add_theme_stylebox_override("panel", _get_high_contrast_style())
	elif _default_panel_style != null:
		_panel.add_theme_stylebox_override("panel", _default_panel_style)
	
	_name_label.add_theme_font_size_override("font_size", AccessibilityManager.get_effective_font_size(20))
	_text_label.add_theme_font_size_override("font_size", AccessibilityManager.get_effective_font_size(18))


func _get_high_contrast_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.98)
	style.border_width_left = 3
	style.border_width_top = 3
	style.border_width_right = 3
	style.border_width_bottom = 3
	style.border_color = Color(1, 1, 1, 1)
	style.corner_radius_top_left = 4
	style.corner_radius_top_right = 4
	style.corner_radius_bottom_right = 4
	style.corner_radius_bottom_left = 4
	style.content_margin_left = 16
	style.content_margin_top = 12
	style.content_margin_right = 16
	style.content_margin_bottom = 12
	return style


func _on_accessibility_changed(_setting: String, _value: Variant) -> void:
	_update_accessibility()


func start_dialogue(sequence: Array[Dictionary]) -> void:
	_dialogue_sequence = sequence
	_current_index = 0
	visible = true
	_show_line(0)


func _show_line(index: int) -> void:
	var entry: Dictionary = _dialogue_sequence[index]
	
	var raw_name = entry.get("name", "???")
	_name_label.visible = str(raw_name) != ""
	_name_label.text = "-%s-" % raw_name
	_name_label.add_theme_color_override("font_color", entry.get("name_color", Color(1.0, 0.85, 0.2)))
	
	_full_text = entry.get("text", "")
	_text_label.text = _full_text
	var speaker_name := str(entry.get("name", ""))
	if speaker_name == "" or speaker_name == "???":
		AccessibilityManager.announce(_full_text)
	else:
		AccessibilityManager.announce("%s: %s" % [speaker_name, _full_text])
	_text_label.visible_characters = 0
	
	_has_choices = entry.has("choices") and entry["choices"].size() > 0
	_waiting_for_choice = false
	
	var portrait_texture = entry.get("portrait", null)
	if not entry.has("portrait"):
		portrait_texture = speaker_face(speaker_name)
	if portrait_texture != null:
		_portrait.texture = portrait_texture
		_portrait.visible = true
	else:
		_portrait.visible = false
	
	_continue_indicator.visible = false
	_choice_box.visible = false
	
	_is_typing = true
	_visible_chars = 0
	_speed_multiplier = 1.0
	
	if AccessibilityManager.screen_reader_mode:
		_show_full_line()
		if _has_choices:
			_show_choices(entry["choices"])
		else:
			_continue_indicator.visible = true


## Face for a speaker name, or null when the speaker has no face.
func speaker_face(speaker_name: String) -> Texture2D:
	return SPEAKER_FACES.get(speaker_name.strip_edges().to_lower(), null)


func _process(delta: float) -> void:
	if not visible or _dialogue_sequence.is_empty():
		return
	
	if Input.is_action_pressed("ui_accept"):
		_hold_timer += delta
		if _hold_timer >= HOLD_THRESHOLD:
			_is_holding = true
			_speed_multiplier = FAST_FORWARD_MULTIPLIER
	else:
		_hold_timer = 0.0
		if _is_holding:
			_is_holding = false
			_speed_multiplier = 1.0
	
	if _is_typing:
		var speed: float = TYPEWRITER_SPEED * _speed_multiplier
		if AccessibilityManager.screen_reader_mode:
			speed = TYPEWRITER_SPEED * FAST_FORWARD_MULTIPLIER
		
		_visible_chars += speed * delta
		_text_label.visible_characters = int(_visible_chars)
		
		if _visible_chars >= _full_text.length():
			_is_typing = false
			_text_label.visible_characters = -1
			if _has_choices:
				_show_choices(_dialogue_sequence[_current_index]["choices"])
			else:
				_continue_indicator.visible = true


func _show_full_line() -> void:
	_is_typing = false
	_text_label.visible_characters = -1
	_visible_chars = _full_text.length()


func _clear_extra_choices() -> void:
	for b in _extra_choices:
		if is_instance_valid(b):
			b.queue_free()
	_extra_choices.clear()


func _show_choices(choices: Array) -> void:
	_waiting_for_choice = true
	_continue_indicator.visible = false
	_choice_box.visible = true
	_clear_extra_choices()
	
	_choice1.text = choices[0] if choices.size() > 0 else ""
	_choice2.text = choices[1] if choices.size() > 1 else ""
	_choice1.visible = choices.size() > 0
	_choice2.visible = choices.size() > 1
	for i in range(2, choices.size()):
		var b := Button.new()
		b.name = "Choice%d" % (i + 1)
		b.custom_minimum_size = Vector2(220, 40)
		b.add_theme_font_size_override("font_size", 18)
		b.add_theme_font_size_override("font_hover_font_size", 18)
		b.add_theme_color_override("font_color", Color(1, 1, 1, 1))
		b.add_theme_color_override("font_hover_color", Color(1, 1, 1, 1))
		for st in ["normal", "hover", "focus"]:
			var sb = _choice1.get_theme_stylebox(st)
			if sb != null:
				b.add_theme_stylebox_override(st, sb)
		b.text = str(choices[i])
		b.pressed.connect(_on_extra_choice_pressed.bind(i))
		_choice_box.add_child(b)
		_extra_choices.append(b)
	
	if _choice1.visible:
		_choice1.grab_focus()


func _on_extra_choice_pressed(index: int) -> void:
	if not _waiting_for_choice:
		return
	_choice_box.visible = false
	_waiting_for_choice = false
	choice_selected.emit(index)
	_advance()

func _on_choice1_pressed() -> void:
	if not _waiting_for_choice:
		return
	_choice_box.visible = false
	_waiting_for_choice = false
	choice_selected.emit(0)
	_advance()


func _on_choice2_pressed() -> void:
	if not _waiting_for_choice:
		return
	_choice_box.visible = false
	_waiting_for_choice = false
	choice_selected.emit(1)
	_advance()


func _unhandled_input(event: InputEvent) -> void:
	if not visible or _dialogue_sequence.is_empty():
		return
	
	if _waiting_for_choice:
		return
	
	if event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		if _is_typing:
			_show_full_line()
			if _has_choices:
				_show_choices(_dialogue_sequence[_current_index]["choices"])
			else:
				_continue_indicator.visible = true
		elif not _has_choices:
			_advance()
	elif event.is_action_pressed("cancel"):
		get_viewport().set_input_as_handled()
		_skip_dialogue()


func _advance() -> void:
	_current_index += 1
	if _current_index >= _dialogue_sequence.size():
		_end_dialogue()
	else:
		_show_line(_current_index)


func _skip_dialogue() -> void:
	_end_dialogue()


func _end_dialogue() -> void:
	visible = false
	_clear_extra_choices()
	_is_typing = false
	_is_holding = false
	_waiting_for_choice = false
	_hold_timer = 0.0
	_speed_multiplier = 1.0
	_dialogue_sequence.clear()
	_current_index = 0
	dialogue_finished.emit()
