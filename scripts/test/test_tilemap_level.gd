extends SceneTree

func _init() -> void:
	var packed: PackedScene = load("res://scenes/levels/level_1_tilemap.tscn")
	if packed == null:
		print("FAIL: could not load scene")
		quit(1)
		return
	var level: Node = packed.instantiate()
	root.add_child(level)
	await process_frame
	await process_frame

	var tile_map: TileMapLayer = level.get_node("TileMapLayer")
	var player: CharacterBody2D = level.get_node("Player")
	var exit_area: Area2D = level.get_node("ExitArea")
	print("tile_set sources: ", tile_map.tile_set.get_source_count() if tile_map.tile_set else 0)
	print("player pos: ", player.position)
	print("exit pos: ", exit_area.position)

	var filled := 0
	for row in 16:
		for col in 16:
			if tile_map.get_cell_source_id(Vector2i(col, row)) != -1:
				filled += 1
	print("filled cells: ", filled)

	var expected_spawn := Vector2(3 * 48 + 24, 2 * 48 + 24)
	if player.position.distance_to(expected_spawn) > 1.0:
		print("FAIL: spawn mismatch got=", player.position, " want=", expected_spawn)
		quit(1)
		return
	print("PASS: spawn")

	# move right
	var start := player.position
	for i in 60:
		player.velocity = Vector2(80, 0)
		player.move_and_slide()
	if player.position.x <= start.x + 10:
		print("FAIL: cannot move right")
		quit(1)
		return
	print("PASS: move right x=", player.position.x)

	# top wall: start clearly below wall (wall bottom y=48, player half=14 => min y=62)
	player.position = Vector2(168, 100)
	for i in 40:
		player.velocity = Vector2(0, -120)
		player.move_and_slide()
	if player.position.y < 61.0:
		print("FAIL: wall did not block up (y=", player.position.y, ")")
		quit(1)
		return
	print("PASS: top wall blocks y=", player.position.y)

	# railing: railing row is row 4 (y=192..240). Stand below at y=240+14=254, move up
	player.position = Vector2(5 * 48 + 24, 4 * 48 + 48 + 14)
	var y0 := player.position.y
	for i in 40:
		player.velocity = Vector2(0, -120)
		player.move_and_slide()
	if player.position.y < y0 - 20:
		print("FAIL: railing did not block (y=", player.position.y, " from ", y0, ")")
		quit(1)
		return
	print("PASS: railing blocks y=", player.position.y)

	# path to exit via right-side corridor (avoid desk at col12 row6)
	player.position = Vector2(9 * 48 + 24, 3 * 48 + 24)
	var waypoints: Array[Vector2] = [
		Vector2(13 * 48 + 24, 5 * 48 + 24),
		Vector2(13 * 48 + 24, 9 * 48 + 24),
		exit_area.position,
	]
	var reached_exit := false
	var wp_i := 0
	for i in 600:
		if wp_i < waypoints.size() and player.position.distance_to(waypoints[wp_i]) < 12.0:
			wp_i += 1
		var target: Vector2 = waypoints[wp_i] if wp_i < waypoints.size() else exit_area.position
		var dir := (target - player.position).normalized()
		player.velocity = dir * 100.0
		player.move_and_slide()
		if player.position.distance_to(exit_area.position) < 20.0:
			reached_exit = true
			break
	print("reached_exit: ", reached_exit, " player=", player.position, " exit=", exit_area.position, " wp=", wp_i)
	if not reached_exit:
		print("FAIL: could not reach exit")
		quit(1)
		return
	print("PASS: exit reachable")

	# confirm Area2D detects once physics settles
	player.velocity = Vector2.ZERO
	player.position = exit_area.position
	await physics_frame
	await physics_frame
	await physics_frame
	if not exit_area.overlaps_body(player):
		print("FAIL: Area2D does not overlap player at exit p=", player.position, " e=", exit_area.position)
		quit(1)
		return
	print("PASS: Area2D overlap")

	print("ALL PASS")
	quit(0)
