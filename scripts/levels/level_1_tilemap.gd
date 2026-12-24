extends Node2D

@onready var _tile_map: TileMapLayer = $TileMapLayer
@onready var _props: Node2D = $Props
@onready var _player: CharacterBody2D = $Player
@onready var _animated_sprite: AnimatedSprite2D = $Player/AnimatedSprite2D
@onready var _camera: Camera2D = $Player/Camera2D
@onready var _char_label: Label = $UILayer/CharLabel
@onready var _exit_area: Area2D = $ExitArea

const SPEED: float = 80.0
const DASH_MULTIPLIER: float = 2.0
const ACCELERATION: float = 400.0
const FRICTION: float = 400.0
const JUMP_VELOCITY: float = -200.0
const GRAVITY: float = 500.0
const TILE: int = 48

const SRC_A5: int = 0
const SRC_B: int = 1
const SRC_MARIO: int = 2

const A5_FLOOR: Vector2i = Vector2i(0, 2)
const A5_FLOOR_B: Vector2i = Vector2i(1, 2)
const A5_WALL: Vector2i = Vector2i(4, 3)
const A5_WALL_TOP: Vector2i = Vector2i(0, 0)
const B_STAIRS: Vector2i = Vector2i(1, 0)
const B_STAIRS_DOWN: Vector2i = Vector2i(9, 0)

const MAP: Array[String] = [
	"################",
	"#..............#",
	"#..P.....SSS...#",
	"#..............#",
	"#..RRRRRR......#",
	"#..............#",
	"#..B....K...D..#",
	"#..............#",
	"#..T...........#",
	"#...........E..#",
	"#..............#",
	"################",
]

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
	},
]
var _current_character: int = 0
var _pause_menu: Control = null

func _ready() -> void:
	_build_tileset()
	_paint_map()
	_place_mario_props()
	_load_character(0)
	_exit_area.body_entered.connect(_on_exit_entered)

func _build_tileset() -> void:
	var ts := TileSet.new()
	ts.tile_size = Vector2i(TILE, TILE)
	ts.add_physics_layer()
	ts.set_physics_layer_collision_layer(0, 1)
	ts.set_physics_layer_collision_mask(0, 1)

	var a5 := TileSetAtlasSource.new()
	a5.texture = load("res://assets/tilesets/inside/Inside_A5.png")
	a5.texture_region_size = Vector2i(TILE, TILE)
	for y in range(16):
		for x in range(8):
			a5.create_tile(Vector2i(x, y))
	ts.add_source(a5, SRC_A5)
	_add_full_collision(a5, A5_WALL)
	_add_full_collision(a5, A5_WALL_TOP)

	var b := TileSetAtlasSource.new()
	b.texture = load("res://assets/tilesets/inside/Inside_B.png")
	b.texture_region_size = Vector2i(TILE, TILE)
	for y in range(16):
		for x in range(16):
			b.create_tile(Vector2i(x, y))
	ts.add_source(b, SRC_B)
	for coord in [
		Vector2i(9, 2), Vector2i(10, 2), Vector2i(11, 2),
		Vector2i(2, 6), Vector2i(3, 6),
		Vector2i(6, 7), Vector2i(7, 7),
		Vector2i(10, 7), Vector2i(11, 7),
		Vector2i(4, 13), Vector2i(5, 13),
	]:
		_add_full_collision(b, coord)

	var mario_tex: Texture2D = load("res://assets/tilesets/mario/props/qblock.png")
	if mario_tex:
		var mario := TileSetAtlasSource.new()
		mario.texture = mario_tex
		mario.texture_region_size = Vector2i(mario_tex.get_width(), mario_tex.get_height())
		mario.create_tile(Vector2i(0, 0))
		ts.add_source(mario, SRC_MARIO)
		_add_full_collision(mario, Vector2i(0, 0))

	_tile_map.tile_set = ts

func _add_full_collision(source: TileSetAtlasSource, coord: Vector2i) -> void:
	if not source.has_tile(coord):
		return
	var td := source.get_tile_data(coord, 0)
	td.add_collision_polygon(0)
	td.set_collision_polygon_points(0, 0, PackedVector2Array([
		Vector2(-TILE / 2.0, -TILE / 2.0),
		Vector2(TILE / 2.0, -TILE / 2.0),
		Vector2(TILE / 2.0, TILE / 2.0),
		Vector2(-TILE / 2.0, TILE / 2.0),
	]))

func _paint_map() -> void:
	_tile_map.clear()
	for row in MAP.size():
		var line := MAP[row]
		for col in line.length():
			var ch := line[col]
			var atlas: Vector2i = A5_FLOOR
			var src := SRC_A5
			match ch:
				"#":
					atlas = A5_WALL_TOP if row == 0 else A5_WALL
					src = SRC_A5
				"R":
					src = SRC_B
					atlas = Vector2i(2, 6)
				"S":
					src = SRC_B
					atlas = B_STAIRS if col < 9 else B_STAIRS_DOWN
				"B":
					src = SRC_B
					atlas = Vector2i(2, 6)
				"K":
					src = SRC_B
					atlas = Vector2i(6, 7)
				"D":
					src = SRC_B
					atlas = Vector2i(10, 7)
				"T":
					src = SRC_B
					atlas = Vector2i(4, 13)
				"E", "P", ".":
					atlas = A5_FLOOR_B if (row + col) % 2 == 1 else A5_FLOOR
					src = SRC_A5
			_tile_map.set_cell(Vector2i(col, row), src, atlas)
			if ch == "P":
				_player.position = Vector2(col * TILE + TILE / 2.0, row * TILE + TILE / 2.0)
			elif ch == "E":
				_exit_area.position = Vector2(col * TILE + TILE / 2.0, row * TILE + TILE / 2.0)

func _place_mario_props() -> void:
	var qblock_tex: Texture2D = load("res://assets/tilesets/mario/props/qblock.png")
	if qblock_tex:
		var spr := Sprite2D.new()
		spr.texture = qblock_tex
		spr.position = Vector2(9 * TILE + TILE / 2.0, 1 * TILE + TILE / 2.0)
		_props.add_child(spr)
	var pipe_tex: Texture2D = load("res://assets/tilesets/mario/props/pipe_top_green.png")
	if pipe_tex:
		var spr2 := Sprite2D.new()
		spr2.texture = pipe_tex
		spr2.position = Vector2(14 * TILE + TILE / 2.0, 1 * TILE + TILE / 2.0)
		_props.add_child(spr2)

func _on_exit_entered(body: Node2D) -> void:
	if body == _player:
		print("[Level1Tilemap] Exit reached")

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
	print("[Level1Tilemap] Loaded: %s" % char_data["name"])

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
			if _animated_sprite.animation != walk_name or not _animated_sprite.is_playing():
				_animated_sprite.play(walk_name)
			if char_name == "Sonic":
				var max_f = _animated_sprite.sprite_frames.get_frame_count(walk_name)
				_animated_sprite.frame = 1 if max_f > 1 else 0
			else:
				_animated_sprite.frame = 0
			_animated_sprite.flip_h = false
			_animated_sprite.stop()
			return
	if _animated_sprite.sprite_frames.has_animation("idle"):
		if _animated_sprite.animation != "idle": _animated_sprite.play("idle")
		_animated_sprite.frame = 0
		_animated_sprite.stop()
