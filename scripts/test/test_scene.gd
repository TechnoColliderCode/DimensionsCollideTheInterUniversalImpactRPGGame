extends Node2D

@onready var _player: CharacterBody2D = $Player
@onready var _animated_sprite: AnimatedSprite2D = $Player/AnimatedSprite2D
@onready var _camera: Camera2D = $Player/Camera2D
@onready var _back_button: Button = $UILayer/BackButton
@onready var _char_label: Label = $UILayer/CharLabel

const SPEED: float = 150.0
const DASH_MULTIPLIER: float = 2.0
const ACCELERATION: float = 600.0
const FRICTION: float = 500.0

var _velocity := Vector2.ZERO
var _facing_direction: String = "down"
var _is_walking: bool = false

var _characters: Array[Dictionary] = [
	{
		"name": "Mario",
		"path": "res://assets/sprites/portraits/analysis/mario",
		"overworld": "res://assets/sprites/characters/mario/overworld"
	},
	{
		"name": "Sonic",
		"path": "res://assets/sprites/portraits/analysis/sonic",
		"overworld": "res://assets/sprites/characters/sonic/overworld"
	},
	{
		"name": "Sailor Moon",
		"path": "res://assets/sprites/portraits/analysis/sailor_moon",
		"overworld": ""
	}
]
var _current_character: int = 0


func _ready() -> void:
	_back_button.pressed.connect(_on_back_pressed)
	_load_character(0)


func _load_character(index: int) -> void:
	_current_character = index
	var char_data = _characters[index]
	var sprite_frames := SpriteFrames.new()
	
	sprite_frames.add_animation("idle")
	sprite_frames.set_animation_speed("idle", 8.0)
	sprite_frames.set_animation_loop("idle", true)
	
	sprite_frames.add_animation("walk_down")
	sprite_frames.set_animation_speed("walk_down", 12.0)
	sprite_frames.set_animation_loop("walk_down", true)
	
	sprite_frames.add_animation("walk_up")
	sprite_frames.set_animation_speed("walk_up", 12.0)
	sprite_frames.set_animation_loop("walk_up", true)
	
	sprite_frames.add_animation("walk_left")
	sprite_frames.set_animation_speed("walk_left", 12.0)
	sprite_frames.set_animation_loop("walk_left", true)
	
	sprite_frames.add_animation("walk_right")
	sprite_frames.set_animation_speed("walk_right", 12.0)
	sprite_frames.set_animation_loop("walk_right", true)
	
	# Try overworld sprites first if available
	var overworld_path = char_data.get("overworld", "")
	var loaded_from_overworld := false
	if overworld_path != "":
		loaded_from_overworld = _load_overworld_sprites(sprite_frames, overworld_path)
	
	if not loaded_from_overworld:
		var anims = ["idle", "walk_down", "walk_up", "walk_left", "walk_right"]
		for anim in anims:
			var dir_path = "%s/%s" % [char_data["path"], anim]
			var frame_index := 0
			while true:
				var frame_path = "%s/frame_%02d.png" % [dir_path, frame_index]
				var texture = load(frame_path)
				if texture == null:
					break
				sprite_frames.add_frame(anim, texture)
				frame_index += 1
	
	_animated_sprite.sprite_frames = sprite_frames
	_animated_sprite.play("idle")
	_char_label.text = "Character: %s (Press ESC to switch)" % char_data["name"]
	print("[TestScene] Loaded: %s" % char_data["name"])


func _load_overworld_sprites(sprite_frames: SpriteFrames, base_path: String) -> bool:
	# Try to load sheets
	var idle_sheet = load("%s/idle/%s_idle_sheet.png" % [base_path, base_path.split("/")[-1]])
	if idle_sheet == null:
		# Try other naming patterns
		var dir = DirAccess.open("%s/idle" % base_path)
		if dir:
			dir.list_dir_begin()
			var file = dir.get_next()
			while file != "":
				if file.ends_with(".png") and not file.ends_with(".import"):
					idle_sheet = load("%s/idle/%s" % [base_path, file])
					break
				file = dir.get_next()
			dir.list_dir_end()
	
	if idle_sheet:
		# 32x32 frames, try to split
		var sheet_size = idle_sheet.get_size()
		var frame_w = 32
		var frame_h = 32
		if sheet_size.x % frame_w == 0 and sheet_size.y % frame_h == 0:
			var cols = int(sheet_size.x / frame_w)
			var rows = int(sheet_size.y / frame_h)
			# For simple cases, use first frame as idle and spread across animations
			for r in rows:
				for c in cols:
					var region = Rect2(c * frame_w, r * frame_h, frame_w, frame_h)
					var atlas = AtlasTexture.new()
					atlas.atlas = idle_sheet
					atlas.region = region
					var anim = "idle"
					if r == 0 and c < 4:
						sprite_frames.add_frame("walk_down", atlas)
					elif r == 1 and c < 4:
						sprite_frames.add_frame("walk_left", atlas)
					elif r == 2 and c < 4:
						sprite_frames.add_frame("walk_right", atlas)
					elif r == 3 and c < 4:
						sprite_frames.add_frame("walk_up", atlas)
					sprite_frames.add_frame(anim, atlas)
			return true
	
	# Try individual frames in overworld/idle/
	var dir = DirAccess.open("%s/idle" % base_path)
	if dir:
		dir.list_dir_begin()
		var file = dir.get_next()
		var frames = []
		while file != "":
			if file.ends_with(".png") and not file.ends_with(".import"):
				var tex = load("%s/idle/%s" % [base_path, file])
				if tex:
					frames.append(tex)
			file = dir.get_next()
		dir.list_dir_end()
		if frames.size() > 0:
			for tex in frames:
				sprite_frames.add_frame("idle", tex)
				sprite_frames.add_frame("walk_down", tex)
				sprite_frames.add_frame("walk_up", tex)
				sprite_frames.add_frame("walk_left", tex)
				sprite_frames.add_frame("walk_right", tex)
			return true
	
	return false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("cancel"):
		_cycle_character()


func _cycle_character() -> void:
	_current_character += 1
	if _current_character >= _characters.size():
		_current_character = 0
	_load_character(_current_character)


func _physics_process(delta: float) -> void:
	var input_dir := Vector2.ZERO
	
	if Input.is_action_pressed("ui_up"):
		input_dir.y -= 1
	if Input.is_action_pressed("ui_down"):
		input_dir.y += 1
	if Input.is_action_pressed("ui_left"):
		input_dir.x -= 1
	if Input.is_action_pressed("ui_right"):
		input_dir.x += 1
	
	input_dir = input_dir.normalized()
	
	if input_dir != Vector2.ZERO:
		var target_speed := SPEED * (DASH_MULTIPLIER if Input.is_action_pressed("dash") else 1.0)
		_velocity = _velocity.move_toward(input_dir * target_speed, ACCELERATION * delta)
		_is_walking = true
		_update_facing(input_dir)
	else:
		_velocity = _velocity.move_toward(Vector2.ZERO, FRICTION * delta)
		_is_walking = false
	
	_player.velocity = _velocity
	_player.move_and_slide()
	_update_animation()
	_clamp_player_position()


func _update_facing(dir: Vector2) -> void:
	if abs(dir.x) > abs(dir.y):
		if dir.x > 0:
			_facing_direction = "right"
		else:
			_facing_direction = "left"
	else:
		if dir.y > 0:
			_facing_direction = "down"
		else:
			_facing_direction = "up"


func _update_animation() -> void:
	if _is_walking:
		var anim_name = "walk_%s" % _facing_direction
		if _animated_sprite.animation != anim_name:
			_animated_sprite.play(anim_name)
	else:
		if _animated_sprite.animation != "idle":
			_animated_sprite.play("idle")


func _clamp_player_position() -> void:
	var player_pos := _player.global_position
	player_pos.x = clampf(player_pos.x, 32, 1824)
	player_pos.y = clampf(player_pos.y, 32, 1440)
	_player.global_position = player_pos


func _on_back_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")
