## Battle Character Template (Side-View, 48x48 per frame)
##
## Sprite sheet layout:
##   Row 0: Idle/Standing  (F1-F4, subtle breathing loop)
##   Row 1: Attack         (F1-F4: windup, strike, follow-through, recovery)
##   Row 2: Hurt/Damaged   (F1-F4)
##   Row 3: Victory        (F1-F4)
##
## Each frame is 48x48 pixels. Total sheet: 192x192.
## Place at: res://assets/sprites/battles/<name>_battle.png

extends Node2D

## ATB
var atb_speed: float = 50.0
var atb_charge: float = 0.0
var atb_max: float = 100.0
var atb_full: bool = false

## Stats
var hp: int = 100
var max_hp: int = 100
var mp: int = 50
var max_mp: int = 50
var attack: int = 10
var defense: int = 5
var speed: int = 10

## State
enum State { IDLE, CHOOSING, ACTING, HURT, DEAD }
var state: State = State.IDLE

@onready var _sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var _atb_bar: ProgressBar = $ATBBar


func _process(delta: float) -> void:
	if state == State.DEAD:
		return

	# ATB fills over time
	if not atb_full:
		atb_charge = minf(atb_charge + atb_speed * delta, atb_max)
		if atb_charge >= atb_max:
			atb_full = true
			state = State.CHOOSING

	if _atb_bar:
		_atb_bar.value = atb_charge


func reset_atb() -> void:
	atb_charge = 0.0
	atb_full = false
	if state != State.DEAD:
		state = State.IDLE


func take_damage(amount: int) -> void:
	var actual = maxi(amount - defense, 1)
	hp -= actual
	if hp <= 0:
		hp = 0
		state = State.DEAD
		_sprite.play("hurt")
	else:
		state = State.HURT
		_sprite.play("hurt")


func is_alive() -> bool:
	return hp > 0


func setup_from_sheet(sheet: Texture2D, fps: float = 6.0) -> void:
	_sprite.sprite_frames = SpriteFrames.new()
	var directions := ["idle", "attack", "hurt", "victory"]
	for i in directions.size():
		var anim_name = directions[i]
		for c in 4:
			var atlas := AtlasTexture.new()
			atlas.atlas = sheet
			atlas.region = Rect2(c * 48, i * 48, 48, 48)
			_sprite.sprite_frames.add_frame(anim_name, atlas, c)
		_sprite.sprite_frames.set_animation_speed(anim_name, fps)
		_sprite.sprite_frames.set_animation_loop(anim_name, true)
	_sprite.play("idle")
