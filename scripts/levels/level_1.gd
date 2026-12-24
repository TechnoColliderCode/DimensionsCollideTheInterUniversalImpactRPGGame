extends Node2D

@onready var _player: CharacterBody2D = $Player
@onready var _animated_sprite: AnimatedSprite2D = $Player/AnimatedSprite2D
@onready var _camera: Camera2D = $Player/Camera2D
@onready var _char_label: Label = $UILayer/CharLabel

const SPEED: float = 80.0
const DASH_MULTIPLIER: float = 2.0
const ACCELERATION: float = 400.0
const FRICTION: float = 400.0
const JUMP_VELOCITY: float = -200.0
const GRAVITY: float = 500.0

var _velocity := Vector2.ZERO
var _facing_direction: String = "down"
var _is_walking: bool = false
var _is_jumping: bool = false
var _jump_timer: float = 0.0
const JUMP_DURATION: float = 0.4
const JUMP_HEIGHT: float = 24.0

var _characters: Array[Dictionary] = [
	{
		"name": "Mario",
		"walk_sheet": "res://assets/sprites/characters/mario/overworld/walk/mario_walk_sheet.png",
		"idle_sheet": "res://assets/sprites/characters/mario/overworld/idle/mario_idle_sheet.png",
		"jump_sheet": "res://assets/sprites/characters/mario/overworld/jump/mario_jump_sheet.png",
		"walk_cols": 4, "walk_rows": 4,
		"idle_cols": 4, "idle_rows": 1,
		"jump_cols": 4, "jump_rows": 3,
		"walk_cell": Vector2(40, 37),
		"idle_cell": Vector2(41, 40),
		"jump_cell": Vector2(50, 48),
	},
	{
		"name": "Luigi",
		"walk_sheet": "res://assets/sprites/characters/luigi/overworld/walk/luigi_walk_sheet.png",
		"idle_sheet": "res://assets/sprites/characters/luigi/overworld/idle/luigi_idle_sheet.png",
		"jump_sheet": "",
		"walk_cols": 4, "walk_rows": 4,
		"idle_cols": 4, "idle_rows": 1,
		"jump_cols": 0, "jump_rows": 0,
		"walk_cell": Vector2(47, 47),
		"idle_cell": Vector2(40, 41),
		"jump_cell": Vector2(0, 0),
	},
	{
		"name": "Sonic",
		"walk_sheet": "res://assets/sprites/characters/sonic/overworld/walk/Sonic_overworld_template_32x32.png",
		"idle_sheet": "res://assets/sprites/characters/sonic/overworld/idle/Sonic Idle Template.png",
		"jump_sheet": "res://assets/sprites/characters/sonic/overworld/jump/sonic_jump_template_32x32.png",
		"walk_cols": 4, "walk_rows": 4,
		"idle_cols": 4, "idle_rows": 1,
		"jump_cols": 4, "jump_rows": 1,
		"walk_cell": Vector2(34, 33),
		"idle_cell": Vector2(34, 35),
		"jump_cell": Vector2(32, 31),
	},
	{
		"name": "Tails",
		"walk_sheet": "res://assets/sprites/characters/tails/overworld/walk/tails_overworld_template_32x32.png",
		"idle_sheet": "",
		"jump_sheet": "",
		"walk_cols": 4, "walk_rows": 4,
		"idle_cols": 0, "idle_rows": 0,
		"jump_cols": 0, "jump_rows": 0,
		"walk_cell": Vector2(34, 32),
		"idle_cell": Vector2(34, 32),
		"jump_cell": Vector2(32, 32),
	},
	{
		"name": "Knuckles",
		"walk_sheet": "res://assets/sprites/characters/knuckles/overworld/walk/Knuckles_overworld_template_32x32.png",
		"idle_sheet": "",
		"jump_sheet": "",
		"walk_cols": 4, "walk_rows": 4,
		"idle_cols": 0, "idle_rows": 0,
		"jump_cols": 0, "jump_rows": 0,
		"walk_cell": Vector2(34, 34),
		"idle_cell": Vector2(34, 34),
		"jump_cell": Vector2(32, 32),
	}
]
var _current_character: int = 0
var _pause_menu: Control = null

func _ready() -> void:
	_load_character(0)

func _load_character(index: int) -> void:
	_current_character = index
	var char_data = _characters[index]
	var sprite_frames := SpriteFrames.new()
	var anims := {}
	if char_data.get("walk_sheet", "") != "":
		if char_data.get("walk_cols", 1) == 1 and char_data.get("walk_rows", 1) == 1:
			anims["walk_down"] = {"sheet": char_data["walk_sheet"], "cols": 1, "rows": 1, "cell": char_data.get("walk_cell", Vector2(32,32)), "row": 0}
			anims["walk_left"] = {"sheet": char_data["walk_sheet"], "cols": 1, "rows": 1, "cell": char_data.get("walk_cell", Vector2(32,32)), "row": 0}
			anims["walk_right"] = {"sheet": char_data["walk_sheet"], "cols": 1, "rows": 1, "cell": char_data.get("walk_cell", Vector2(32,32)), "row": 0}
			anims["walk_up"] = {"sheet": char_data["walk_sheet"], "cols": 1, "rows": 1, "cell": char_data.get("walk_cell", Vector2(32,32)), "row": 0}
		elif char_data.get("walk_rows", 1) == 1 and char_data.get("walk_cols", 1) > 1:
			anims["walk_down"] = {"sheet": char_data["walk_sheet"], "cols": char_data["walk_cols"], "rows": 1, "cell": char_data["walk_cell"], "row": 0}
			anims["walk_left"] = {"sheet": char_data["walk_sheet"], "cols": char_data["walk_cols"], "rows": 1, "cell": char_data["walk_cell"], "row": 0}
			anims["walk_right"] = {"sheet": char_data["walk_sheet"], "cols": char_data["walk_cols"], "rows": 1, "cell": char_data["walk_cell"], "row": 0}
			anims["walk_up"] = {"sheet": char_data["walk_sheet"], "cols": char_data["walk_cols"], "rows": 1, "cell": char_data["walk_cell"], "row": 0}
		else:
			anims["walk_down"] = {"sheet": char_data["walk_sheet"], "cols": char_data["walk_cols"], "rows": char_data["walk_rows"], "cell": char_data["walk_cell"], "row": 0}
			anims["walk_left"] = {"sheet": char_data["walk_sheet"], "cols": char_data["walk_cols"], "rows": char_data["walk_rows"], "cell": char_data["walk_cell"], "row": 1}
			anims["walk_right"] = {"sheet": char_data["walk_sheet"], "cols": char_data["walk_cols"], "rows": char_data["walk_rows"], "cell": char_data["walk_cell"], "row": 2}
			anims["walk_up"] = {"sheet": char_data["walk_sheet"], "cols": char_data["walk_cols"], "rows": char_data["walk_rows"], "cell": char_data["walk_cell"], "row": 3}
	if char_data.get("jump_sheet", "") != "":
		var jump_row_down = 0 if char_data.get("jump_rows", 1) <= 1 else 1
		var jump_row_up = 0 if char_data.get("jump_rows", 1) <= 1 else 2
		anims["jump_down"] = {"sheet": char_data["jump_sheet"], "cols": char_data["jump_cols"], "rows": char_data["jump_rows"], "cell": char_data["jump_cell"], "row": jump_row_down}
		anims["jump_left"] = {"sheet": char_data["jump_sheet"], "cols": char_data["jump_cols"], "rows": char_data["jump_rows"], "cell": char_data["jump_cell"], "row": 0}
		anims["jump_right"] = {"sheet": char_data["jump_sheet"], "cols": char_data["jump_cols"], "rows": char_data["jump_rows"], "cell": char_data["jump_cell"], "row": 0}
		anims["jump_up"] = {"sheet": char_data["jump_sheet"], "cols": char_data["jump_cols"], "rows": char_data["jump_rows"], "cell": char_data["jump_cell"], "row": jump_row_up}
	for anim_name in anims:
		var anim_data = anims[anim_name]
		sprite_frames.add_animation(anim_name)
		sprite_frames.set_animation_speed(anim_name, 8.0)
		sprite_frames.set_animation_loop(anim_name, anim_name.begins_with("walk_"))
		var sheet = load(anim_data["sheet"])
		if sheet == null: continue
		var cols = anim_data["cols"]
		var cell_w = anim_data["cell"].x
		var cell_h = anim_data["cell"].y
		var row = anim_data.get("row", 0)
		for c in cols:
			var atlas := AtlasTexture.new()
			atlas.atlas = sheet
			atlas.region = Rect2(c * cell_w, row * cell_h, cell_w, cell_h)
			sprite_frames.add_frame(anim_name, atlas)
	if char_data.get("idle_sheet", "") != "" and not sprite_frames.has_animation("idle"):
		sprite_frames.add_animation("idle")
		sprite_frames.set_animation_speed("idle", 8.0)
		sprite_frames.set_animation_loop("idle", true)
		var sheet = load(char_data["idle_sheet"])
		if sheet:
			var cols = char_data.get("idle_cols", 1)
			var cell_w = char_data.get("idle_cell", Vector2(32,32)).x
			var cell_h = char_data.get("idle_cell", Vector2(32,32)).y
			for c in cols:
				var atlas := AtlasTexture.new()
				atlas.atlas = sheet
				atlas.region = Rect2(c * cell_w, 0, cell_w, cell_h)
				sprite_frames.add_frame("idle", atlas)
	_animated_sprite.sprite_frames = sprite_frames
	_animated_sprite.scale = Vector2(1.0, 1.0)
	_animated_sprite.offset = Vector2(0, 0)
	if sprite_frames.has_animation("idle"):
		_animated_sprite.play("idle")
		_animated_sprite.frame = 0
		_animated_sprite.stop()
	elif sprite_frames.has_animation("walk_down"):
		_animated_sprite.play("walk_down")
		_animated_sprite.frame = 0
		_animated_sprite.stop()
	else:
		_animated_sprite.play()
	_char_label.text = "Character: %s | Q: Switch | Space: Jump" % char_data["name"]
	print("[Level1] Loaded: %s" % char_data["name"])

func _unhandled_input(event: InputEvent) -> void:
	if _pause_menu != null:
		return
	if event.is_action_pressed("cancel"):
		call_deferred("_open_pause_menu")
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_Q:
		_cycle_character()
	if event.is_action_pressed("jump"):
		_try_jump()

func _open_pause_menu() -> void:
	if _pause_menu != null:
		return
	var pause_scene: PackedScene = load("res://scenes/ui/pause_menu.tscn")
	_pause_menu = pause_scene.instantiate()
	$UILayer.add_child(_pause_menu)
	_pause_menu.closed.connect(func() -> void: _pause_menu = null)

func _try_jump() -> void:
	if _is_jumping: return
	_is_jumping = true
	_jump_timer = JUMP_DURATION

func _cycle_character() -> void:
	_current_character += 1
	if _current_character >= _characters.size():
		_current_character = 0
	_load_character(_current_character)

func _physics_process(delta: float) -> void:
	if _pause_menu != null:
		return
	if _is_jumping:
		_jump_timer -= delta
		var progress := 1.0 - (_jump_timer / JUMP_DURATION)
		_animated_sprite.position.y = -sin(progress * PI) * JUMP_HEIGHT
		if _jump_timer <= 0:
			_is_jumping = false
			_animated_sprite.position.y = 0
	var input_dir := Vector2.ZERO
	if Input.is_action_pressed("ui_up"): input_dir = Vector2(0,-1)
	elif Input.is_action_pressed("ui_down"): input_dir = Vector2(0,1)
	elif Input.is_action_pressed("ui_left"): input_dir = Vector2(-1,0)
	elif Input.is_action_pressed("ui_right"): input_dir = Vector2(1,0)
	if input_dir != Vector2.ZERO:
		var target_speed := SPEED * (DASH_MULTIPLIER if Input.is_action_pressed("dash") else 1.0)
		_velocity.x = move_toward(_velocity.x, input_dir.x * target_speed, ACCELERATION * delta)
		if not _is_jumping: _velocity.y = move_toward(_velocity.y, input_dir.y * target_speed, ACCELERATION * delta)
		_is_walking = true
		_update_facing(input_dir)
	else:
		_velocity.x = move_toward(_velocity.x, 0, FRICTION * delta)
		if not _is_jumping: _velocity.y = move_toward(_velocity.y, 0, FRICTION * delta)
		_is_walking = false
	_player.velocity = _velocity
	_player.move_and_slide()
	_velocity = _player.velocity
	_update_animation()

func _update_facing(dir: Vector2) -> void:
	if abs(dir.x) > abs(dir.y):
		_facing_direction = "right" if dir.x > 0 else "left"
	else:
		_facing_direction = "down" if dir.y > 0 else "up"

func _update_animation() -> void:
	_animated_sprite.flip_h = false
	_animated_sprite.scale = Vector2(1.0, 1.0)
	if not _animated_sprite.sprite_frames: return
	if _is_jumping:
		var jump_name = "jump_%s" % _facing_direction
		if _animated_sprite.sprite_frames.has_animation(jump_name):
			_animated_sprite.flip_h = (_facing_direction == "left")
			if _animated_sprite.animation != jump_name: _animated_sprite.play(jump_name)
			return
	if _is_walking:
		var walk_name = "walk_%s" % _facing_direction
		if _animated_sprite.sprite_frames.has_animation(walk_name):
			if _animated_sprite.animation != walk_name or not _animated_sprite.is_playing():
				_animated_sprite.play(walk_name)
			_animated_sprite.flip_h = false
			return
	if _current_character >= 0 and _current_character < _characters.size():
		var char_data = _characters[_current_character]
		var char_name = char_data.get("name", "")
		var walk_name = "walk_%s" % _facing_direction
		if _animated_sprite.sprite_frames.has_animation(walk_name):
			if _animated_sprite.animation != walk_name: _animated_sprite.play(walk_name)
			if char_name == "Sonic":
				var max_f = _animated_sprite.sprite_frames.get_frame_count(walk_name)
				_animated_sprite.frame = 1 if max_f > 1 else 0
			else:
				_animated_sprite.frame = 0
			if _facing_direction == "right" or _facing_direction == "left":
				_animated_sprite.flip_h = false
			else:
				_animated_sprite.flip_h = false
			_animated_sprite.stop()
			return
	if _animated_sprite.sprite_frames.has_animation("idle"):
		if _animated_sprite.animation != "idle": _animated_sprite.play("idle")
		_animated_sprite.frame = 0
		_animated_sprite.stop()
