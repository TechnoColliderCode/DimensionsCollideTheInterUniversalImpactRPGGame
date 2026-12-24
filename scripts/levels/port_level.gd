extends Node2D
## Ported SMRPGSS map level. Builds background, collision and exit areas from
## assets/port/map_<id>/map.json at runtime; exits switch maps by reloading
## this scene with the next map/spawn stored in statics.

const PORT_ROOT: String = "res://assets/port"
const TILE: int = 48
## World Map (map 3): level markers show the original "Enter <level>?" text
## with Yes/No, then warp. Only the maps in port_config "maps" exist here.
const WORLD_MAP_ID: int = 3
const WORLD_MAP_FILE: String = "res://assets/port/map_3/world_map.json"
const WORLD_MAP_SPEAKER: String = "World Map"
## World Map (map 3) arrivals: exits from the ported SMRPGSS maps still carry
## the old SMRPGSS world map cells. Map them to the World 1 path cells.
const WORLD_MAP_ARRIVALS: Dictionary = {
	Vector2i(1, 7): Vector2i(20, 14),   # Mario Pad -> path next to World 1-1
	Vector2i(1, 4): Vector2i(21, 14),   # Mushroom Pass -> World 1-1
	Vector2i(4, 4): Vector2i(27, 13),   # Mushroom Pass 2 -> World 1-2
	Vector2i(11, 9): Vector2i(35, 13),  # Mushroom Way -> World 1-3
	Vector2i(14, 5): Vector2i(45, 13),  # Mushroom Bridge -> World 1-4
	Vector2i(9, 11): Vector2i(16, 14),  # Toad House -> Save Game Room
}
const DIALOGUE_SCENE: String = "res://scenes/ui/dialogue_box.tscn"
## Music track per map id (looped while the map is loaded).
const MAP_MUSIC: Dictionary = {
	3: "res://assets/audio/SMASMB3Wrl1Map.mp3",
	8: "res://assets/audio/Mario World (overWorld).mp3",
	10: "res://assets/audio/Mario is Everyone's Star.mp3",
	11: "res://assets/audio/m64crs1.mp3",
}

## Scene-level override: when >= 0 (and no exit is pending) load this map id
## instead of port_config's level_1_map. Used by level_sonic.tscn (MV maps).
@export var default_map: int = -1

## Survive scene reloads: set by an exit, consumed in _ready/_place_player.
static var _next_map: int = -1
static var _next_spawn: Vector2i = Vector2i(-1, -1)

@onready var _player: CharacterBody2D = $Player
@onready var _animated_sprite: AnimatedSprite2D = $Player/AnimatedSprite2D
@onready var _camera: Camera2D = $Player/Camera2D
@onready var _info_label: Label = $UILayer/Label
@onready var _char_label: Label = $UILayer/CharLabel

## RM2k grid walking: one tile per step, no sliding. Slowed down to feel
## like the source game on the larger 48 px tiles; Shift dash = twice as fast.
const STEP_TIME: float = 0.2
const DASH_STEP_TIME: float = 0.1
## New jump sound for Mario and Luigi only.
const JUMP_SFX: String = "res://assets/audio/8d82b5_Superstar_Saga_Jump_Sound_Effect.mp3"
## The new jump file is quiet, so it gets extra loudness.
const JUMP_SFX_VOLUME_DB: float = 12.0
const JUMP_DURATION: float = 0.4
const JUMP_HEIGHT: float = 24.0
const CHARACTER_SCALE: Vector2 = Vector2(2.0, 2.0)
## Bed tiles whose blanket is an "Above" tile on walkable floor. The hero is
## drawn above the star overlay on these tiles, so he stays visible in bed
## instead of being hidden under the blanket (map 10: red and green bed).
const HERO_OVER_BED_CELLS: Dictionary = {
	10: [Vector2i(2, 6), Vector2i(3, 6), Vector2i(4, 6), Vector2i(7, 6), Vector2i(8, 6)],
}
## RM2k charset sprites (map 10 opening): 24x32 frames in 72x128 blocks.
const CHARSET_ROOT: String = "res://assets/port/map_10/opening/charsets/"
const CHARSET_SCALE: Vector2 = Vector2(2.0, 2.0)
const CHARSET_OFFSET: Vector2 = Vector2(0.0, -4.0)

var _map_id: int = -1
var _map: Dictionary = {}
var _blocked: Array = []
## RM2k passability per cell as hex rows (1 down, 2 left, 4 right, 8 up).
## Empty for older maps: those fall back to the blocked grid.
var _passage: Array = []
var _width: int = 0
var _height: int = 0

var _velocity := Vector2.ZERO
var _facing_direction: String = "down"
var _is_walking: bool = false
var _is_jumping: bool = false
var _jump_timer: float = 0.0
var _is_stepping: bool = false
var _step_from := Vector2.ZERO
var _step_to := Vector2.ZERO
var _step_elapsed: float = 0.0
var _step_time: float = STEP_TIME
var _traveling: bool = false
var _initial_overlap_check: bool = true
var _exit_areas: Array[Area2D] = []
## Star tiles (RM2k Above flag) drawn over the hero, even when he walks under them.
var _star_overlay: Sprite2D = null
## Cells where the hero draws above the star overlay (map 10 beds).
var _hero_overlay_cells: Array = []
## RM2k parallax panorama drawn behind the map (transparent map tiles show it).
## Original RM2k pixels are 1/3 of the 48 px map tiles here.
const PANO_UPSCALE: float = 3.0
var _panorama: Sprite2D = null
var _pano_size: Vector2 = Vector2.ZERO
var _pano_loop_x: bool = false
var _pano_loop_y: bool = false
var _pano_auto_x: bool = false
var _pano_auto_y: bool = false
var _pano_sx: int = 0
var _pano_sy: int = 0
## Parallax pan in 1/16 px, like EasyRPG Game_Map::Parallax panorama pan_x/pan_y.
var _pano_pan_x: float = 0.0
var _pano_pan_y: float = 0.0
var _pano_cam_x16: float = -1.0
var _pano_cam_y16: float = -1.0
## SMRPGSS maps that exist in the port (port_config "maps"). Exits and World
## Map markers only go to these, so they never load a Sonic (MV) map that
## shares the same number (for example 267 or 272).
var _sm2k_maps: Array = []
## World Map level markers: {x, y, prompt, level, target_map, tx, ty}.
var _world_map_markers: Array = []
var _world_map_marker: Dictionary = {}
var _world_map_dialogue: Control = null
var _world_map_busy: bool = false
var _world_map_answer: int = -1
var _world_map_missing_shown: bool = false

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
## RM2k charset sprite mode (map 10): animations walk_down/left/right/up.
var _charset_mode: bool = false
var _charset_frames: SpriteFrames = null
## Cutscene / event dialogue: player input and exits stay off.
var _cutscene_locked: bool = false
var _pad_opening = null
## Ported map events (people, enemies, item blocks): port_events.gd node.
var _events = null

func _ready() -> void:
	_load_map()
	_start_map_music()
	_place_player()
	_load_character(0)
	if _map_id == 10:
		_setup_pad_opening()

## Looped background music for this map (none when the map has no track).
func _start_map_music() -> void:
	var path: String = str(MAP_MUSIC.get(_map_id, ""))
	if path == "" or not ResourceLoader.exists(path):
		return
	var stream = load(path)
	if stream is AudioStreamMP3:
		stream.loop = true
	var player := AudioStreamPlayer.new()
	player.name = "MapMusic"
	player.stream = stream
	add_child(player)
	player.play()

func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("[PortLevel] file not found: %s" % path)
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("[PortLevel] cannot open: %s" % path)
		return {}
	var data = JSON.parse_string(f.get_as_text())
	if data is Dictionary:
		return data
	push_error("[PortLevel] invalid JSON: %s" % path)
	return {}

func _load_map() -> void:
	var config := _read_json(PORT_ROOT + "/port_config.json")
	_sm2k_maps = []
	for m in config.get("maps", []):
		_sm2k_maps.append(int(m))
	if _next_map >= 0:
		_map_id = _next_map
		_next_map = -1
	elif default_map >= 0:
		_map_id = default_map
	else:
		_map_id = int(config.get("level_1_map", 10))
	_map = _read_json("%s/map_%d/map.json" % [PORT_ROOT, _map_id])
	if _map.is_empty():
		push_error("[PortLevel] missing map.json for map %d" % _map_id)
		return
	_width = int(_map.get("width", 0))
	_height = int(_map.get("height", 0))
	_blocked = _map.get("blocked", [])
	_passage = _map.get("passage", [])
	_hero_overlay_cells = HERO_OVER_BED_CELLS.get(_map_id, [])
	_build_panorama()

	var tex: Texture2D = load("%s/map_%d/%s" % [PORT_ROOT, _map_id, str(_map.get("image", "map.png"))])
	if tex:
		var spr := Sprite2D.new()
		spr.texture = tex
		spr.centered = false
		spr.position = Vector2.ZERO
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		spr.z_index = -2
		add_child(spr)

	_build_over_layers()

	_build_collision()
	if _map_id == WORLD_MAP_ID:
		_setup_world_map()
	elif not _setup_events():
		_build_exits()

	_camera.limit_left = 0
	_camera.limit_top = 0
	_camera.limit_right = _width * TILE
	_camera.limit_bottom = _height * TILE

	_info_label.text = "%s | Arrows: Move | Z/Enter: Action | X: Menu | Q: Switch | Space: Jump" % str(_map.get("name", "Map %d" % _map_id))
	print("[PortLevel] entered map %d (%s)" % [_map_id, str(_map.get("name", ""))])
	var am := get_tree().root.get_node_or_null("AccessibilityManager")
	if am:
		am.announce("Entered %s." % str(_map.get("name", "Map %d" % _map_id)))

## Map events (assets/port/map_<id>/events.json). Returns false when the map
## has no compiled events, so the old exit-only path is used.
func _setup_events() -> bool:
	if not FileAccess.file_exists("%s/map_%d/events.json" % [PORT_ROOT, _map_id]):
		return false
	var events_script = load("res://scripts/levels/port_events.gd")
	if events_script == null:
		return false
	_events = events_script.new()
	_events.name = "PortEvents"
	add_child(_events)
	_events.setup(self, $UILayer)
	return true


func _build_collision() -> void:
	var body := StaticBody2D.new()
	body.name = "MapCollision"
	for y in _height:
		var row: String = _blocked[y]
		var x := 0
		while x < _width:
			if row[x] == "1":
				var run := 1
				while x + run < _width and row[x + run] == "1":
					run += 1
				var cs := CollisionShape2D.new()
				var rect := RectangleShape2D.new()
				rect.size = Vector2(run * TILE, TILE)
				cs.shape = rect
				cs.position = Vector2((x + run * 0.5) * TILE, (y + 0.5) * TILE)
				body.add_child(cs)
				x += run
			else:
				x += 1
	add_child(body)

func _build_exits() -> void:
	for ex in _map.get("exits", []):
		var target := int(ex.get("target_map", -1))
		# SMRPGSS maps link only to SMRPGSS maps. Sonic (MV) maps share the
		# same numbers, so an unported level must never load one by mistake.
		if _sm2k_maps.has(_map_id) and not _sm2k_maps.has(target):
			continue
		if not FileAccess.file_exists("%s/map_%d/map.json" % [PORT_ROOT, target]):
			continue  # unported target: exit stays disabled in v1
		if not _map_walkable(target):
			continue  # cutscene/connector room (no walkable cells): would trap the player
		var area := Area2D.new()
		area.collision_layer = 0
		area.collision_mask = 1
		var cs := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = Vector2(TILE, TILE)
		cs.shape = rect
		cs.position = Vector2(TILE * 0.5, TILE * 0.5)
		area.add_child(cs)
		area.position = Vector2(int(ex.get("x", 0)) * TILE, int(ex.get("y", 0)) * TILE)
		area.set_meta("exit", ex)
		area.set_meta("was_out", true)
		add_child(area)
		_exit_areas.append(area)
		area.body_entered.connect(_on_exit_body_entered.bind(area))
		area.body_exited.connect(_on_exit_body_exited.bind(area))

## True when the target map has at least one walkable cell (cutscene/story
## rooms and *tc connector maps are fully blocked -- entering them would
## strand the player, since v1 has no events to transfer them back out).
var _walkable_cache := {}

func _map_walkable(id: int) -> bool:
	if _walkable_cache.has(id):
		return _walkable_cache[id]
	var ok := false
	var tm := _read_json("%s/map_%d/map.json" % [PORT_ROOT, id])
	for row in tm.get("blocked", []):
		if str(row).contains("0"):
			ok = true
			break
	_walkable_cache[id] = ok
	return ok

func _on_exit_body_entered(body: Node2D, area: Area2D) -> void:
	if body != _player or _traveling or _cutscene_locked:
		return
	if str(area.get_meta("exit").get("trigger", "touch")) != "touch":
		return
	if not area.get_meta("was_out", true):
		return
	# Map 10 door: Luigi shouts his line before the move to map 11.
	if _pad_opening != null and not _pad_opening.handle_exit(area.get_meta("exit")):
		return
	_travel(area.get_meta("exit"))

func _on_exit_body_exited(body: Node2D, area: Area2D) -> void:
	if body != _player:
		return
	area.set_meta("was_out", true)

func _travel(ex: Dictionary) -> void:
	if _traveling:
		return
	_traveling = true
	_next_map = int(ex.get("target_map", -1))
	_next_spawn = Vector2i(int(ex.get("tx", 1)), int(ex.get("ty", 1)))
	# Exits fire from Area2D physics callbacks; Godot forbids removing the
	# level (reload) inside that callback, so reload on the next idle frame.
	_deferred_reload.call_deferred()


func _deferred_reload() -> void:
	get_tree().reload_current_scene()

func _place_player() -> void:
	var sx := 1
	var sy := 1
	if _next_spawn.x >= 0:
		sx = _next_spawn.x
		sy = _next_spawn.y
		_next_spawn = Vector2i(-1, -1)
	else:
		var spawn: Dictionary = _map.get("spawn", {"x": 1, "y": 1})
		sx = int(spawn.get("x", 1))
		sy = int(spawn.get("y", 1))
	if _map_id == WORLD_MAP_ID:
		var cell := Vector2i(sx, sy)
		if WORLD_MAP_ARRIVALS.has(cell):
			cell = WORLD_MAP_ARRIVALS[cell]
		elif not _world_map_cell_walkable(cell):
			cell = _world_map_nearest_cell(cell)
		sx = cell.x
		sy = cell.y
	_player.position = Vector2(sx * TILE + TILE * 0.5, sy * TILE + TILE * 0.5)
	_velocity = Vector2.ZERO
	_update_hero_overlay_z()

## True when the World Map cell is on the walkable path network.
func _world_map_cell_walkable(cell: Vector2i) -> bool:
	if cell.x < 0 or cell.y < 0 or cell.x >= _width or cell.y >= _height:
		return false
	if _passage.size() == _height:
		return str(_passage[cell.y])[cell.x].hex_to_int() != 0
	return str(_blocked[cell.y])[cell.x] == "0"

## Nearest walkable World Map cell (old SMRPGSS world map cells fall back here).
func _world_map_nearest_cell(cell: Vector2i) -> Vector2i:
	var best := Vector2i(20, 14)
	var best_d := 1 << 30
	for y in _height:
		for x in _width:
			if not _world_map_cell_walkable(Vector2i(x, y)):
				continue
			var d: int = abs(x - cell.x) + abs(y - cell.y)
			if d < best_d:
				best_d = d
				best = Vector2i(x, y)
	return best

func _load_character(index: int) -> void:
	_charset_mode = false
	_current_character = index
	if index == 0 and _map_id == 10:
		set_charset_character("charset_mlss_mario.png", 0)
		_char_label.text = "Character: Mario | Q: Switch | Space: Jump"
		return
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
	_animated_sprite.scale = CHARACTER_SCALE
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
	print("[PortLevel] Loaded: %s" % char_data["name"])

func _unhandled_input(event: InputEvent) -> void:
	if _pause_menu != null or _cutscene_locked or _world_map_busy:
		return
	if event.is_action_pressed("cancel"):
		call_deferred("_open_pause_menu")
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_Q:
		_cycle_character()
	if event.is_action_pressed("jump"):
		_try_jump()
	# Space is jump; Z/Enter act as the RM2k OK key (Space also maps to confirm,
	# so skip the action when the jump key was the one pressed).
	if event.is_action_pressed("confirm") and not event.is_action_pressed("jump"):
		_try_action()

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
	var cname: String = str(_characters[_current_character].get("name", ""))
	if cname == "Mario" or cname == "Luigi":
		_play_jump_sfx()

func _play_jump_sfx() -> void:
	if not ResourceLoader.exists(JUMP_SFX):
		return
	var stream = load(JUMP_SFX)
	if stream == null:
		return
	var player := AudioStreamPlayer.new()
	player.name = "JumpSFX"
	player.stream = stream
	player.volume_db = JUMP_SFX_VOLUME_DB
	add_child(player)
	player.finished.connect(player.queue_free)
	player.play()

## RM2k OK (Z/Enter): trigger action-type exits on the front tile or own tile.
func _try_action() -> void:
	if _traveling or _cutscene_locked or _is_stepping or _world_map_busy:
		return
	var ptile := Vector2i(int(_player.position.x / TILE), int(_player.position.y / TILE))
	var offset := Vector2i.ZERO
	match _facing_direction:
		"up": offset = Vector2i(0, -1)
		"down": offset = Vector2i(0, 1)
		"left": offset = Vector2i(-1, 0)
		"right": offset = Vector2i(1, 0)
	var front := ptile + offset
	if _events != null and _events.try_action(front, ptile):
		return
	if not _world_map_markers.is_empty() and _world_map_try_action(front, ptile):
		return
	if _pad_opening != null and _pad_opening.handle_action(front, ptile):
		return
	for area in _exit_areas:
		var ex: Dictionary = area.get_meta("exit")
		if str(ex.get("trigger", "touch")) != "action":
			continue
		var et := Vector2i(int(ex.get("x", -1)), int(ex.get("y", -1)))
		if et == front or area.overlaps_body(_player):
			_travel(ex)
			return

## ---------------------------------------------------------------------------
## World Map (map 3): each level marker asks the original "Enter <level>?"
## with Yes/No. Yes warps when the level is in the port, else it says the
## level is not in the game yet. No (or Cancel) closes the box.
## ---------------------------------------------------------------------------

func _setup_world_map() -> void:
	var data := _read_json(WORLD_MAP_FILE)
	_world_map_markers = data.get("markers", [])
	_world_map_dialogue = load(DIALOGUE_SCENE).instantiate()
	_world_map_dialogue.name = "WorldMapDialogue"
	_world_map_dialogue.visible = false
	$UILayer.add_child(_world_map_dialogue)
	_world_map_dialogue.choice_selected.connect(_on_world_map_choice)
	_world_map_dialogue.dialogue_finished.connect(_on_world_map_dialogue_finished)
	# Original event icons (chipset tile events + charset objects). Layer 0
	# icons stay below the hero; layer 1/2 icons (trees, signposts) above.
	_add_world_map_icons("res://assets/port/map_3/world_map_icons.png", -1, "WorldMapIconsBelow")
	_add_world_map_icons("res://assets/port/map_3/world_map_icons_over.png", 1, "WorldMapIconsOver")


func _add_world_map_icons(path: String, z: int, spr_name: String) -> void:
	if not ResourceLoader.exists(path):
		return
	var tex: Texture2D = load(path)
	if tex == null:
		return
	var spr := Sprite2D.new()
	spr.name = spr_name
	spr.texture = tex
	spr.centered = false
	spr.position = Vector2.ZERO
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.z_index = z
	add_child(spr)


## RM2k OK at a marker: front tile first, then the tile under the hero.
func _world_map_try_action(front: Vector2i, player_cell: Vector2i) -> bool:
	var marker: Dictionary = {}
	for m in _world_map_markers:
		if int(m.get("x", -1)) == front.x and int(m.get("y", -1)) == front.y:
			marker = m
			break
	if marker.is_empty():
		for m in _world_map_markers:
			if int(m.get("x", -1)) == player_cell.x and int(m.get("y", -1)) == player_cell.y:
				marker = m
				break
	if marker.is_empty():
		return false
	if str(marker.get("prompt", "")) == "":
		_world_map_go(marker)
		return true
	_world_map_marker = marker
	_world_map_answer = -1
	_world_map_missing_shown = false
	_world_map_busy = true
	var prompt_line: Array[Dictionary] = [{
		"name": WORLD_MAP_SPEAKER,
		"text": str(marker["prompt"]),
		"choices": ["Yes", "No"],
		"portrait": null,
	}]
	_world_map_dialogue.start_dialogue(prompt_line)
	return true


func _on_world_map_choice(index: int) -> void:
	_world_map_answer = index


## A World Map level can be entered when its map is in the port and has at
## least one walkable cell (some source maps are cutscene-only rooms).
func _world_map_has_level(target: int) -> bool:
	return _sm2k_maps.has(target) and _map_walkable(target)


func _on_world_map_dialogue_finished() -> void:
	if _world_map_marker.is_empty():
		_world_map_busy = false
		return
	var marker: Dictionary = _world_map_marker
	if _world_map_answer == 0 and not _world_map_missing_shown:
		if _world_map_has_level(int(marker.get("target_map", -1))):
			_world_map_marker = {}
			_world_map_answer = -1
			_world_map_busy = false
			_world_map_go(marker)
			return
		# Level exists in the source game but is not ported yet.
		_world_map_missing_shown = true
		_world_map_answer = -1
		var level_name := str(marker.get("level", ""))
		if level_name == "":
			level_name = "This level"
		var missing_line: Array[Dictionary] = [{
			"name": WORLD_MAP_SPEAKER,
			"text": "%s is not in the game yet." % level_name,
			"portrait": null,
		}]
		_world_map_dialogue.start_dialogue(missing_line)
		return
	_world_map_marker = {}
	_world_map_answer = -1
	_world_map_missing_shown = false
	_world_map_busy = false


func _world_map_go(marker: Dictionary) -> void:
	_travel({
		"target_map": int(marker.get("target_map", -1)),
		"tx": int(marker.get("tx", 1)),
		"ty": int(marker.get("ty", 1)),
	})


func _cycle_character() -> void:
	_current_character += 1
	if _current_character >= _characters.size():
		_current_character = 0
	_load_character(_current_character)

func _physics_process(delta: float) -> void:
	if _initial_overlap_check:
		_initial_overlap_check = false
		for area in _exit_areas:
			if area.overlaps_body(_player):
				area.set_meta("was_out", false)
	if _pause_menu != null:
		return
	_update_hero_overlay_z()
	_update_panorama(delta)
	if _is_jumping:
		_jump_timer -= delta
		var progress := 1.0 - (_jump_timer / JUMP_DURATION)
		_animated_sprite.position.y = -sin(progress * PI) * JUMP_HEIGHT
		if _jump_timer <= 0:
			_is_jumping = false
			_animated_sprite.position.y = 0
	# An RM2k step always finishes, also when a cutscene or dialogue starts.
	if _is_stepping:
		_step_elapsed += delta
		var t: float = clamp(_step_elapsed / _step_time, 0.0, 1.0)
		_player.position = _step_from.lerp(_step_to, t)
		if t < 1.0:
			_is_walking = true
			_update_animation()
			return
		_is_stepping = false
		_player.position = _step_to
		_player.velocity = Vector2.ZERO
	# Next step starts right away when a direction is held, so the walk
	# animation keeps playing across tiles instead of restarting each tile.
	if not _cutscene_locked and not _world_map_busy:
		var dirv := _input_dir()
		if dirv != Vector2i.ZERO:
			_facing_direction = _dir_name(dirv)
			if _can_step(dirv):
				_begin_step(_hero_cell() + dirv)
				_update_animation()
				return
	_is_walking = false
	_player.velocity = Vector2.ZERO
	_update_animation()


## Direction held on the arrow keys / WASD / gamepad (one axis at a time).
func _input_dir() -> Vector2i:
	if Input.is_action_pressed("move_up"):
		return Vector2i(0, -1)
	if Input.is_action_pressed("move_down"):
		return Vector2i(0, 1)
	if Input.is_action_pressed("move_left"):
		return Vector2i(-1, 0)
	if Input.is_action_pressed("move_right"):
		return Vector2i(1, 0)
	return Vector2i.ZERO


func _dir_name(v: Vector2i) -> String:
	if v.x > 0:
		return "right"
	if v.x < 0:
		return "left"
	if v.y > 0:
		return "down"
	return "up"


func _hero_cell() -> Vector2i:
	return Vector2i(int(floor(_player.position.x / TILE)), int(floor(_player.position.y / TILE)))


## RM2k direction bits for a step: 1 down, 2 left, 4 right, 8 up.
## Hero stays visible on beds: his sprite draws over the star overlay there.
func _update_hero_overlay_z() -> void:
	_animated_sprite.z_index = 2 if _hero_cell() in _hero_overlay_cells else 0


func _dir_bit(v: Vector2i) -> int:
	if v.x > 0:
		return 4
	if v.x < 0:
		return 2
	if v.y > 0:
		return 1
	return 8


func _passage_at(cell: Vector2i) -> int:
	if _events != null:
		var ov: int = _events.passage_at(cell)
		if ov >= 0:
			return ov
	return str(_passage[cell.y])[cell.x].hex_to_int()


## True when the hero may step from his tile in direction dirv. Like RM2k,
## both the tile he leaves (direction of the step) and the tile he enters
## (opposite direction) must allow the move. Luigi's tile is also blocked.
func _can_step(dirv: Vector2i) -> bool:
	var from := _hero_cell()
	var cell := from + dirv
	if cell.x < 0 or cell.y < 0 or cell.x >= _width or cell.y >= _height:
		return false
	if _passage.size() == _height:
		if (_passage_at(from) & _dir_bit(dirv)) == 0:
			return false
		if (_passage_at(cell) & _dir_bit(-dirv)) == 0:
			return false
	elif str(_blocked[cell.y])[cell.x] == "1":
		return false
	if _events != null and _events.blocks_step(cell, dirv):
		return false
	if _pad_opening != null and _pad_opening._luigi != null and _pad_opening._luigi.visible \
			and _pad_opening._luigi_cell() == cell:
		return false
	return true


func _begin_step(target: Vector2i) -> void:
	_step_from = _player.position
	_step_to = Vector2(target.x * TILE + TILE * 0.5, target.y * TILE + TILE * 0.5)
	_step_elapsed = 0.0
	_step_time = DASH_STEP_TIME if Input.is_action_pressed("dash") else STEP_TIME
	_is_stepping = true
	_is_walking = true
	if _events != null:
		_events.on_hero_step(target)


## Star tiles (map_over.png) are always drawn above the hero, as in RM2k where
## the Above flag puts a tile over characters. Everything else (map.png) stays
## below him. No row or depth logic is needed: one overlay sprite above the hero.
func _build_over_layers() -> void:
	var over_path := "%s/map_%d/%s" % [PORT_ROOT, _map_id, str(_map.get("over_image", "map_over.png"))]
	if not FileAccess.file_exists(over_path):
		return
	var over_tex: Texture2D = load(over_path)
	if over_tex == null:
		return
	_star_overlay = Sprite2D.new()
	_star_overlay.name = "StarOverlay"
	_star_overlay.texture = over_tex
	_star_overlay.centered = false
	_star_overlay.position = Vector2.ZERO
	_star_overlay.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_star_overlay.z_index = 1
	add_child(_star_overlay)


## RM2k parallax panorama (map.json "panorama_image"): drawn behind the map,
## so transparent map tiles show it, same as EasyRPG / RPG Maker 2000.
func _build_panorama() -> void:
	var pano_file: String = str(_map.get("panorama_image", ""))
	if pano_file == "":
		return
	var path: String = "%s/map_%d/%s" % [PORT_ROOT, _map_id, pano_file]
	if not ResourceLoader.exists(path):
		return
	var tex: Texture2D = load(path)
	if tex == null:
		return
	var psize: Array = _map.get("panorama_size", [])
	_pano_size = Vector2(float(psize[0]), float(psize[1])) if psize.size() == 2 \
			else tex.get_size() / PANO_UPSCALE
	_pano_loop_x = bool(_map.get("panorama_loop_x", false))
	_pano_loop_y = bool(_map.get("panorama_loop_y", false))
	_pano_auto_x = bool(_map.get("panorama_auto_loop_x", false))
	_pano_auto_y = bool(_map.get("panorama_auto_loop_y", false))
	_pano_sx = int(_map.get("panorama_sx", 0))
	_pano_sy = int(_map.get("panorama_sy", 0))
	_pano_pan_x = 0.0
	_pano_pan_y = 0.0
	_pano_cam_x16 = -1.0
	_pano_cam_y16 = -1.0
	_panorama = Sprite2D.new()
	_panorama.name = "Panorama"
	_panorama.texture = tex
	_panorama.centered = false
	_panorama.position = Vector2.ZERO
	_panorama.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_panorama.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	_panorama.region_enabled = true
	_panorama.region_rect = Rect2(Vector2.ZERO, Vector2(_width * TILE, _height * TILE))
	_panorama.z_index = -3
	add_child(_panorama)


## RM2k auto-loop scroll amount per 1/60 s tick, in 1/16 px.
func _pano_scroll_amt(speed: int) -> float:
	if speed < 0:
		return float(1 << min(-speed, 16))
	return float(-(1 << min(speed, 16)))


## EasyRPG Parallax::ResetPositionX/Y: pan in 1/16 px for a non-looping axis.
## pos16 = camera position in 1/16 px, map/screen/pano in original px.
func _pano_reset_pos(pos16: float, map_px: float, screen_px: float, pano_px: float) -> float:
	var tiles_per_screen: int = int(ceil(screen_px / 16.0))
	if map_px <= tiles_per_screen * 16.0 or pano_px <= screen_px:
		return 0.0
	var w: float = map_px - tiles_per_screen * 16.0
	var a: float = minf(w, pano_px - screen_px)
	return 2.0 * a * pos16 / w


## Same maths as EasyRPG Game_Map::Parallax (320x240 screen, 16 px tiles),
## in original RM2k pixels. World positions are PANO_UPSCALE times larger.
func _update_panorama(delta: float) -> void:
	if _panorama == null:
		return
	const SCREEN_W: float = 320.0
	const SCREEN_H: float = 240.0
	var view: Vector2 = get_viewport().get_visible_rect().size / _camera.zoom
	var center: Vector2 = _camera.get_screen_center_position()
	var cam_left: float = (center.x - view.x * 0.5) / PANO_UPSCALE
	var cam_top: float = (center.y - view.y * 0.5) / PANO_UPSCALE
	var map_w: float = float(_width) * 16.0
	var map_h: float = float(_height) * 16.0
	var cx16: float = clampf(cam_left, 0.0, maxf(0.0, map_w - SCREEN_W)) * 16.0
	var cy16: float = clampf(cam_top, 0.0, maxf(0.0, map_h - SCREEN_H)) * 16.0
	if _pano_cam_x16 < 0.0:
		_pano_cam_x16 = cx16
		_pano_cam_y16 = cy16
		_pano_pan_x = cx16
		_pano_pan_y = cy16
	var ticks: float = delta * 60.0
	if _pano_auto_x and _pano_sx != 0:
		_pano_pan_x += _pano_scroll_amt(_pano_sx) * ticks
	if _pano_auto_y and _pano_sy != 0:
		_pano_pan_y += _pano_scroll_amt(_pano_sy) * ticks
	if _pano_loop_x:
		_pano_pan_x += cx16 - _pano_cam_x16
	else:
		_pano_pan_x = _pano_reset_pos(cx16, map_w, SCREEN_W, _pano_size.x)
	if _pano_loop_y:
		_pano_pan_y += cy16 - _pano_cam_y16
	else:
		_pano_pan_y = _pano_reset_pos(cy16, map_h, SCREEN_H, _pano_size.y)
	_pano_cam_x16 = cx16
	_pano_cam_y16 = cy16
	if _pano_size.x > 0.0:
		_pano_pan_x = fposmod(_pano_pan_x, _pano_size.x * 32.0)
	if _pano_size.y > 0.0:
		_pano_pan_y = fposmod(_pano_pan_y, _pano_size.y * 32.0)
	# Plane source offset in original px (EasyRPG: ox = (-pan / 16) / 2).
	var src_x: float = _pano_pan_x / 32.0
	var src_y: float = _pano_pan_y / 32.0
	var tex_size: Vector2 = _pano_size * PANO_UPSCALE
	var offset := Vector2(
		fposmod(src_x * PANO_UPSCALE - cam_left * PANO_UPSCALE, tex_size.x),
		fposmod(src_y * PANO_UPSCALE - cam_top * PANO_UPSCALE, tex_size.y))
	_panorama.region_rect = Rect2(offset, Vector2(_width * TILE, _height * TILE))


func _update_facing(dir: Vector2) -> void:
	if abs(dir.x) > abs(dir.y):
		_facing_direction = "right" if dir.x > 0 else "left"
	else:
		_facing_direction = "down" if dir.y > 0 else "up"

func _update_animation() -> void:
	if _charset_mode:
		_update_charset_animation()
		return
	_animated_sprite.flip_h = false
	_animated_sprite.scale = CHARACTER_SCALE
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


## ---------------------------------------------------------------------------
## RM2k charset sprites and the map 10 (Mario's Pad - Inside) opening event.
## ---------------------------------------------------------------------------

func _setup_pad_opening() -> void:
	var opening_script = load("res://scripts/levels/pad_opening.gd")
	_pad_opening = opening_script.new()
	_pad_opening.name = "PadOpening"
	add_child(_pad_opening)
	_pad_opening.setup(self, $UILayer)

## SpriteFrames from one 72x128 charset block: walk_up/right/down/left, 3
## frames each (row 0 up, 1 right, 2 down, 3 left; middle frame = stand).
func build_charset_frames(sheet_file: String, block: int = 0) -> SpriteFrames:
	var frames := SpriteFrames.new()
	if frames.has_animation("default"):
		frames.remove_animation("default")
	var tex: Texture2D = load(CHARSET_ROOT + sheet_file)
	var bx := (block % 4) * 72
	var by := (block / 4) * 128
	var dirs := ["up", "right", "down", "left"]
	for row in 4:
		var anim_name := "walk_" + str(dirs[row])
		frames.add_animation(anim_name)
		frames.set_animation_speed(anim_name, 8.0)
		frames.set_animation_loop(anim_name, true)
		if tex == null:
			continue
		for c in [0, 1, 2, 1]:
			var at := AtlasTexture.new()
			at.atlas = tex
			at.region = Rect2(bx + c * 24, by + row * 32, 24, 32)
			frames.add_frame(anim_name, at)
	return frames

func set_charset_character(sheet_file: String, block: int = 0) -> void:
	_charset_mode = true
	_charset_frames = build_charset_frames(sheet_file, block)
	_animated_sprite.sprite_frames = _charset_frames
	_animated_sprite.scale = CHARSET_SCALE
	_animated_sprite.offset = CHARSET_OFFSET
	_animated_sprite.flip_h = false
	_animated_sprite.position = Vector2.ZERO
	var anim_name := "walk_%s" % _facing_direction
	if not _charset_frames.has_animation(anim_name):
		anim_name = "walk_down"
	_animated_sprite.play(anim_name)
	_animated_sprite.stop()
	_animated_sprite.frame = 1

func _update_charset_animation() -> void:
	_animated_sprite.flip_h = false
	_animated_sprite.scale = CHARSET_SCALE
	if _animated_sprite.sprite_frames == null:
		return
	var anim_name := "walk_%s" % _facing_direction
	if not _animated_sprite.sprite_frames.has_animation(anim_name):
		anim_name = "walk_down"
	if _is_walking:
		if _animated_sprite.animation != anim_name or not _animated_sprite.is_playing():
			_animated_sprite.play(anim_name)
			_animated_sprite.frame = 0
			_animated_sprite.frame_progress = 0.0
	else:
		if _animated_sprite.animation != anim_name:
			_animated_sprite.play(anim_name)
		_animated_sprite.stop()
		_animated_sprite.frame = 1
