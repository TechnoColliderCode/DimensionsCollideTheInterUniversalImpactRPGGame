extends Node

const SE_DIR := "res://assets/audio/se/"

var _cache: Dictionary = {}


func play(sfx_name: String, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	var path := SE_DIR + sfx_name + ".ogg"
	var stream: AudioStream = _cache.get(path)
	if stream == null:
		if not ResourceLoader.exists(path):
			push_warning("SFX not found: %s" % path)
			return
		stream = load(path)
		_cache[path] = stream
	if stream == null:
		return
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = pitch
	add_child(player)
	player.finished.connect(player.queue_free)
	player.play()


func play_cursor() -> void:
	play("Menu Cursor", -6.0)


func play_ok() -> void:
	play("Menu Option Selected", -4.0, 1.02)


func play_cancel() -> void:
	play("dead", -8.0)


func play_buzzer() -> void:
	play("ST0D_0X_00002", -6.0)


func play_attack() -> void:
	play("S3K_B0", -6.0)


func play_hurt() -> void:
	play("Mario_&_Luigi_SS_Hurt_1", -4.0)


func play_enemy_death() -> void:
	play("Mario_and_Luigi_SS_Enemy_Death", -4.0)


func play_victory() -> void:
	play("mario-level-up-app", -6.0)


func play_battle_start() -> void:
	play("Untitled video - Made with Clipchamp (8)", -6.0)


func play_escaped() -> void:
	play("Mario_and_Luigi_Pipe", -4.0)


func play_press_start() -> void:
	play("PressStart", -4.0)


func play_stage_select_move() -> void:
	play("StageSelect_Move", -4.0)


func play_stage_select_confirm() -> void:
	play("StageSelect_Confirm", -4.0)
