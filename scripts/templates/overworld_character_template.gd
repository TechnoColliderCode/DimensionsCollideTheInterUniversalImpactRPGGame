## Overworld Character Template (32x32, 4 frames, 4 directions)
##
## Sprite sheet layout:
##   Row 0: Walk Down  (frames 1-4)
##   Row 1: Walk Left  (frames 1-4)
##   Row 2: Walk Right (frames 1-4)
##   Row 3: Walk Up    (frames 1-4)
##
## Each frame is 32x32 pixels. Total sheet: 128x128.
## Place your sprite sheet at: res://assets/sprites/characters/<name>_overworld.png

extends CharacterBody2D

const SPEED := 80.0
const DASH_MULTIPLIER := 2.0
const FRICTION := 0.85

@onready var _sprite: AnimatedSprite2D = $AnimatedSprite2D

var _facing := "down"
var _is_moving := false


func _ready() -> void:
	_setup_animations()


func _physics_process(_delta: float) -> void:
	var dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")

	if dir != Vector2.ZERO:
		_is_moving = true
		_update_facing(dir)
		var speed := SPEED * (DASH_MULTIPLIER if Input.is_action_pressed("dash") else 1.0)
		velocity = dir * speed
	else:
		_is_moving = false
		velocity *= FRICTION

	move_and_slide()
	_play_animation()


func _update_facing(dir: Vector2) -> void:
	if abs(dir.x) > abs(dir.y):
		_facing = "right" if dir.x > 0 else "left"
	else:
		_facing = "down" if dir.y > 0 else "up"


func _play_animation() -> void:
	if _is_moving:
		_sprite.play("walk_%s" % _facing)
	else:
		_sprite.play("idle_%s" % _facing)


func _setup_animations() -> void:
	## Call this with your loaded sprite sheet texture.
	## Example:
	##   var sheet = load("res://assets/sprites/characters/mario_overworld.png")
	##   _setup_from_sheet(sheet)
	pass


func _setup_from_sheet(sheet: Texture2D) -> void:
	_sprite.sprite_frames = SpriteFrames.new()

	var directions: Array[String] = ["down", "left", "right", "up"]
	var fps := 6.0

	for i in directions.size():
		var dir := directions[i]
		var frames := PackedVector2Array()

		# Walk frames (row i, columns 0-3)
		for c in 4:
			var region := Rect2(c * 32, i * 32, 32, 32)
			var atlas := AtlasTexture.new()
			atlas.atlas = sheet
			atlas.region = region
			_sprite.sprite_frames.add_frame("walk_%s" % dir, atlas, c)

		# Idle = frame 0 of walk
		_sprite.sprite_frames.add_frame("idle_%s" % dir, _sprite.sprite_frames.get_frame_texture("walk_%s" % dir, 0))

	_sprite.play("idle_down")
