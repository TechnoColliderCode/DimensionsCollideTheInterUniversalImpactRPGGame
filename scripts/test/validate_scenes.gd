extends SceneTree
func _init() -> void:
	for p in [
		"res://scenes/levels/level_1.tscn",
		"res://scenes/levels/level_1_tilemap.tscn",
		"res://scenes/levels/level_1_test.tscn",
		"res://scenes/levels/level_sonic.tscn",
		"res://scenes/main/main.tscn",
	]:
		var ps: PackedScene = load(p)
		print("load ", p, " => ", ps)
		if ps:
			var n = ps.instantiate()
			print("  instantiate type=", n.get_class(), " name=", n.name)
			root.add_child(n)
			await process_frame
			print("  children=", n.get_child_count())
			if p == "res://scenes/levels/level_1.tscn":
				var n_ov := 0
				var kinds := {}
				for c in n.get_children():
					if c is Sprite2D and String(c.name).begins_with("ov_"):
						n_ov += 1
						var k := String(c.name).split("_")[1]
						kinds[k] = int(kinds.get(k, 0)) + 1
				print("  over segments=", n_ov, " kinds=", kinds)
			if p == "res://scenes/levels/level_sonic.tscn":
				print("  map_id=", n.get("_map_id"), " default_map=", n.get("default_map"))
				var bg := 0
				for c in n.get_children():
					if c is Sprite2D:
						bg += 1
				print("  sprite children=", bg)
			n.queue_free()
	# check textures
	for t in [
		"res://assets/tilesets/inside/Inside_A5.png",
		"res://assets/tilesets/inside/Inside_B.png",
		"res://assets/tilesets/mario/props/qblock.png",
		"res://assets/tilesets/mario/props/pipe_top_green.png",
		"res://assets/port/map_10/map.png",
		"res://assets/port/map_10/map_over.png",
		"res://assets/port/map_3/map.png",
		"res://assets/port/map_3/map_over.png",
		"res://assets/port/map_2025/map.png",
		"res://assets/port/map_2025/map_over.png",
		"res://assets/port/map_2090/map.png",
		"res://assets/port/map_2105/map.png",
	]:
		var tex = load(t)
		print("tex ", t, " => ", tex)
	# accessibility / TTS smoke test
	var am = root.get_node_or_null("AccessibilityManager")
	print("AccessibilityManager autoload => ", am)
	if am:
		am.announce("Validation test announcement.")
		print("  last_message=", am.last_message, " speech_enabled=", am.speech_enabled, " voice_id=", am.voice_id)
		am.set_speech_enabled(false)
		am.set_speech_enabled(true)
	quit(0)
