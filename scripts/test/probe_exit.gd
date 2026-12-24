extends SceneTree
func _init() -> void:
	var packed: PackedScene = load("res://scenes/levels/level_1_tilemap.tscn")
	var level: Node = packed.instantiate()
	root.add_child(level)
	await process_frame
	await process_frame
	var player: CharacterBody2D = level.get_node("Player")
	var exit_area: Area2D = level.get_node("ExitArea")
	print("monitoring=", exit_area.monitoring, " monitorable=", exit_area.monitorable)
	print("area layer=", exit_area.collision_layer, " mask=", exit_area.collision_mask)
	print("player layer=", player.collision_layer, " mask=", player.collision_mask)
	var shape := exit_area.get_node("CollisionShape2D") as CollisionShape2D
	print("shape=", shape.shape, " disabled=", shape.disabled, " pos=", shape.position)
	exit_area.position = player.position
	await process_frame
	await process_frame
	print("overlaps after place on player: ", exit_area.overlaps_body(player))
	# move player onto exit from scene
	exit_area.position = Vector2(600, 456)
	player.position = Vector2(600, 456)
	await process_frame
	await process_frame
	print("overlaps both on exit: ", exit_area.overlaps_body(player))
	# test with monitoring and different positions
	for offset in [Vector2.ZERO, Vector2(10,0), Vector2(20,0), Vector2(30,0), Vector2(40,0)]:
		player.position = Vector2(600, 456) + offset
		await process_frame
		print("offset ", offset, " overlaps=", exit_area.overlaps_body(player))
	quit(0)
