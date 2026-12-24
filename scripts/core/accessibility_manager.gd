extends Node

## Global accessibility settings singleton

var screen_reader_mode: bool = false
var typewriter_speed: float = 30.0
var audio_feedback: bool = true
var high_contrast: bool = false
var text_scale: float = 1.0

## Text-to-speech (merged from the GH accessibility prototype)
var speech_enabled: bool = true
var voice_id: String = ""
var last_message: String = ""

signal setting_changed(setting: String, value: Variant)
signal announcement_made(message: String)


func _ready() -> void:
	_load_settings()
	_pick_voice()


func toggle_screen_reader_mode() -> void:
	screen_reader_mode = !screen_reader_mode
	if screen_reader_mode:
		typewriter_speed = 0.0
	else:
		typewriter_speed = 30.0
	setting_changed.emit("screen_reader_mode", screen_reader_mode)


func toggle_high_contrast() -> void:
	high_contrast = !high_contrast
	setting_changed.emit("high_contrast", high_contrast)


func toggle_audio_feedback() -> void:
	audio_feedback = !audio_feedback
	setting_changed.emit("audio_feedback", audio_feedback)


func set_text_scale(scale: float) -> void:
	text_scale = clampf(scale, 0.8, 1.5)
	setting_changed.emit("text_scale", text_scale)


func get_effective_font_size(base_size: int) -> int:
	return int(base_size * text_scale)


func announce(message: String, interrupt: bool = true) -> void:
	var clean_message := message.strip_edges()
	if clean_message.is_empty():
		return

	last_message = clean_message
	announcement_made.emit(clean_message)
	print("[Accessibility] " + clean_message)

	if speech_enabled:
		_speak(clean_message, interrupt)


func repeat_last_announcement() -> void:
	if not last_message.is_empty():
		announce(last_message)


func set_speech_enabled(enabled: bool) -> void:
	speech_enabled = enabled
	if speech_enabled:
		announce("Speech enabled.")
	else:
		DisplayServer.tts_stop()
		print("[Accessibility] Speech disabled.")
	setting_changed.emit("speech_enabled", speech_enabled)


func _pick_voice() -> void:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH):
		return
	var locale_voices := DisplayServer.tts_get_voices_for_language(OS.get_locale_language())
	if not locale_voices.is_empty():
		voice_id = locale_voices[0]
		return

	var voices := DisplayServer.tts_get_voices()
	if voices.is_empty():
		print("[Accessibility] No system text to speech voices were found.")
		return

	voice_id = str(voices[0].get("id", ""))


func _speak(message: String, interrupt: bool = true) -> void:
	if voice_id.is_empty():
		return
	if not DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH):
		return

	DisplayServer.tts_speak(message, voice_id, 50, 1.0, 1.0, 0, interrupt)


func _load_settings() -> void:
	var config := ConfigFile.new()
	var err := config.load("user://accessibility.cfg")
	if err == OK:
		screen_reader_mode = config.get_value("accessibility", "screen_reader_mode", false)
		audio_feedback = config.get_value("accessibility", "audio_feedback", true)
		high_contrast = config.get_value("accessibility", "high_contrast", false)
		text_scale = config.get_value("accessibility", "text_scale", 1.0)
		speech_enabled = config.get_value("accessibility", "speech_enabled", true)
		if screen_reader_mode:
			typewriter_speed = 0.0


func save_settings() -> void:
	var config := ConfigFile.new()
	config.set_value("accessibility", "screen_reader_mode", screen_reader_mode)
	config.set_value("accessibility", "audio_feedback", audio_feedback)
	config.set_value("accessibility", "high_contrast", high_contrast)
	config.set_value("accessibility", "text_scale", text_scale)
	config.set_value("accessibility", "speech_enabled", speech_enabled)
	config.save("user://accessibility.cfg")
