## Jump Template for Mario Characters (32x32, 4 frames)
##
## Sprite sheet layout:
##   Row 0: Jump (frames 1-4)
##     F1: Launch  (crouch/prepare)
##     F2: Rise    (ascending)
##     F3: Peak    (at apex, hang time)
##     F4: Fall    (descending)
##
## Each frame is 32x32 pixels. Total sheet: 128x32.
## Place your sprite sheet at: res://assets/sprites/characters/<name>_jump.png

extends AnimatedSprite2D

var _jump_velocity := -200.0
var _gravity := 500.0
var _is_jumping := false


func setup_jump_animation(sheet: Texture2D, anim_name: String = "jump", fps: float = 8.0) -> void:
	sprite_frames = SpriteFrames.new()

	var frame_names := ["launch", "rise", "peak", "fall"]
	for c in 4:
		var region := Rect2(c * 32, 0, 32, 32)
		var atlas := AtlasTexture.new()
		atlas.atlas = sheet
		atlas.region = region
		sprite_frames.add_frame(anim_name, atlas, c)

	sprite_frames.set_animation_speed(anim_name, fps)
	sprite_frames.set_animation_loop(anim_name, false)
	play(anim_name)


func start_jump() -> void:
	if _is_jumping:
		return
	_is_jumping = true
	play("jump")


func _physics_process(delta: float) -> void:
	if not _is_jumping:
		return

	var body := get_parent() as CharacterBody2D
	if body == null:
		_is_jumping = false
		return

	# Advance frame based on vertical velocity
	if body.velocity.y < -50:
		frame = 1  # rise
	elif abs(body.velocity.y) <= 50:
		frame = 2  # peak
	else:
		frame = 3  # fall

	body.velocity.y += _gravity * delta

	if body.is_on_floor() and body.velocity.y >= 0:
		_is_jumping = false
		frame = 0  # landing
