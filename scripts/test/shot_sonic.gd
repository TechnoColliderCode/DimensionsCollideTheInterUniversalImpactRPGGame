extends SceneTree

func _init() -> void:
	var packed: PackedScene = load("res://scenes/levels/level_sonic.tscn")
	var level: Node = packed.instantiate()
	root.add_child(level)
	for i in 30:
		await process_frame
	await create_timer(0.5).timeout
	var vp := root.get_viewport()
	var img: Image = vp.get_texture().get_image()
	var out := "C:/Users/jaydi/AppData/Local/Temp/opencode/level_sonic_shot.png"
	img.save_png(out)
	print("saved ", out, " size=", img.get_size())
	var non_black := 0
	for x in range(0, img.get_width(), 40):
		for y in range(0, img.get_height(), 40):
			var c := img.get_pixel(x, y)
			if c.r + c.g + c.b > 0.05:
				non_black += 1
	print("non_black_samples=", non_black)
	print("map_id=", level.get("_map_id"), " player_pos=", level.get("_player").position if level.get("_player") else "n/a")
	quit(0)
