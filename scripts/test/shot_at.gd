extends SceneTree

# Usage: Godot --path <proj> --script res://scripts/test/shot_at.gd -- <map> <x> <y>
# Places the hero at tile (x,y) on map <map> and saves a viewport screenshot.

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var map_id := int(args[0]) if args.size() > 0 else 2025
	var tx := int(args[1]) if args.size() > 1 else -1
	var ty := int(args[2]) if args.size() > 2 else -1
	var out := "C:/Users/jaydi/AppData/Local/Temp/opencode/shot_at_%d_%d_%d.png" % [map_id, tx, ty]
	var pl = load("res://scripts/levels/port_level.gd")
	pl._next_map = map_id
	if tx >= 0 and ty >= 0:
		pl._next_spawn = Vector2i(tx, ty)
	var packed: PackedScene = load("res://scenes/levels/level_sonic.tscn")
	var level: Node = packed.instantiate()
	root.add_child(level)
	for i in 30:
		await process_frame
	await create_timer(0.5).timeout
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out, " size=", img.get_size())
	print("map_id=", level.get("_map_id"), " player_pos=", level.get("_player").position)
	quit(0)
