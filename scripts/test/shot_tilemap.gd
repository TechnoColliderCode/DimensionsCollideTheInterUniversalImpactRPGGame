extends SceneTree

func _init() -> void:
	var packed: PackedScene = load("res://scenes/levels/level_1_tilemap.tscn")
	var level: Node = packed.instantiate()
	root.add_child(level)
	# wait for paint + render
	for i in 30:
		await process_frame
	await create_timer(0.5).timeout
	var vp := root.get_viewport()
	var img: Image = vp.get_texture().get_image()
	var out := "C:/Users/jaydi/AppData/Local/Temp/opencode/tilemap_shot.png"
	img.save_png(out)
	print("saved ", out, " size=", img.get_size())
	# sample pixels
	var non_black := 0
	for x in range(0, img.get_width(), 40):
		for y in range(0, img.get_height(), 40):
			var c := img.get_pixel(x, y)
			if c.r + c.g + c.b > 0.05:
				non_black += 1
	print("non_black_samples=", non_black)
	# specific samples
	for p in [Vector2i(200,150), Vector2i(400,300), Vector2i(600,400), Vector2i(168,120)]:
		if p.x < img.get_width() and p.y < img.get_height():
			print("px ", p, " = ", img.get_pixel(p.x, p.y))
	quit(0)
