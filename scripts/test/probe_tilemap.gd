extends SceneTree
func _init() -> void:
	var packed: PackedScene = load("res://scenes/levels/level_1_tilemap.tscn")
	var level: Node = packed.instantiate()
	root.add_child(level)
	process_frame.emit()
	await process_frame
	var tm: TileMapLayer = level.get_node("TileMapLayer")
	var ts: TileSet = tm.tile_set
	print("physics layers: ", ts.get_physics_layers_count())
	if ts.get_physics_layers_count() > 0:
		print("layer0 mask: ", ts.get_physics_layer_collision_mask(0))
		print("layer0 layer: ", ts.get_physics_layer_collision_layer(0))
	var a5 := ts.get_source(0) as TileSetAtlasSource
	var coord := Vector2i(0, 0)  # A5_WALL_TOP
	var td := a5.get_tile_data(coord, 0)
	print("wall_top has_tile: ", a5.has_tile(coord))
	print("wall_top poly count: ", td.get_collision_polygons_count(0))
	if td.get_collision_polygons_count(0) > 0:
		print("wall_top pts: ", td.get_collision_polygon_points(0, 0))
	# check a painted wall cell
	var cell := Vector2i(0, 0)
	print("cell0 source: ", tm.get_cell_source_id(cell), " atlas: ", tm.get_cell_atlas_coords(cell))
	# try moving player into top wall from below
	var player: CharacterBody2D = level.get_node("Player")
	player.position = Vector2(168, 70)
	for i in 20:
		player.velocity = Vector2(0, -80)
		player.move_and_slide()
	print("after move up from 70: y=", player.position.y)
	quit(0)
