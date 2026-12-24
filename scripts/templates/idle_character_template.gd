## Idle Character Template (32x32, 4 frames)
##
## Sprite sheet layout:
##   Row 0: Idle (frames 1-4, subtle breathing/blinking loop)
##
## Each frame is 32x32 pixels. Total sheet: 128x32.
## Place your sprite sheet at: res://assets/sprites/characters/<name>_idle.png

extends AnimatedSprite2D


func setup_idle_animation(sheet: Texture2D, anim_name: String = "idle", fps: float = 4.0) -> void:
	sprite_frames = SpriteFrames.new()

	for c in 4:
		var region := Rect2(c * 32, 0, 32, 32)
		var atlas := AtlasTexture.new()
		atlas.atlas = sheet
		atlas.region = region
		sprite_frames.add_frame(anim_name, atlas, c)

	sprite_frames.set_animation_speed(anim_name, fps)
	sprite_frames.set_animation_loop(anim_name, true)
	play(anim_name)
