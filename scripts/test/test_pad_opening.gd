extends SceneTree
## Headless check for the Mario's Pad (map 10) opening port.
## Run: godot --headless --path . --script res://scripts/test/test_pad_opening.gd

var _fails: int = 0

func _check(ok: bool, what: String) -> void:
	if ok:
		print("  PASS ", what)
	else:
		_fails += 1
		print("  FAIL ", what)


func _tile(node: Node2D) -> Vector2i:
	return Vector2i(int(node.position.x / 48.0), int(node.position.y / 48.0))


func _initialize() -> void:
	_run.call_deferred()


func _close_dialogue(opening, dlg) -> void:
	dlg.call("_advance")
	var g := 0
	while opening._say_active and g < 600:
		await process_frame
		g += 1
	await process_frame
	await physics_frame


func _run() -> void:
	var am = root.get_node_or_null("AccessibilityManager")
	var scene: PackedScene = load("res://scenes/levels/level_1.tscn")
	_check(scene != null, "level_1.tscn loads")
	if scene == null:
		quit(1)
		return
	var level = scene.instantiate()
	root.add_child(level)
	var opening = level._pad_opening
	_check(opening != null, "PadOpening node exists on map 10")
	if opening == null:
		quit(1)
		return
	opening.fast_forward = true
	_check(level._charset_mode, "hero uses the RM2k charset sprite")
	_check(level._cutscene_locked, "input locked while cutscene plays")

	# --- Opening cutscene runs to the end ---
	var guard := 0
	while not opening.opening_done and guard < 3000:
		await process_frame
		guard += 1
	_check(opening.opening_done, "cutscene finished (frames=%d)" % guard)
	await process_frame
	await physics_frame
	_check(_tile(level._player) == Vector2i(3, 6), "hero stays in bed at (3,6), got %s" % str(_tile(level._player)))
	_check(level._cutscene_locked == false, "input unlocked after cutscene")
	_check(opening._luigi != null and opening._luigi.visible, "Luigi visible after cutscene")
	_check(opening._luigi_cell() == Vector2i(31, 6), "Luigi at (31,6), got %s" % str(opening._luigi_cell()))
	_check(level._facing_direction == "right", "hero faces right (got %s)" % level._facing_direction)
	var spr: AnimatedSprite2D = level._animated_sprite
	print("    hero anim=%s frame=%d playing=%s sheet=%s" % [str(spr.animation), spr.frame, str(spr.is_playing()), opening._hero_sheet])
	_check(str(spr.animation) == "walk_right" and spr.frame == 1, "hero idle right frame")

	# --- Inspect: dressers and the key ---
	var dlg: Control = opening._dialogue
	_check(opening.handle_action(Vector2i(10, 5), Vector2i(10, 6)), "dresser action consumed")
	_check(dlg.visible and dlg._full_text == "Mario's dresser.", "dresser text: %s" % dlg._full_text)
	_check(str(am.last_message).contains("Mario's dresser."), "dresser announced: %s" % str(am.last_message))
	await _close_dialogue(opening, dlg)
	_check(not dlg.visible and not level._cutscene_locked, "dialogue closes and unlocks")

	_check(opening.handle_action(Vector2i(16, 5), Vector2i(16, 6)), "key action consumed")
	_check(dlg._full_text == "The key to Star Haven... It was given\nto Mario as a present for saving Star Haven.", "key text: %s" % dlg._full_text)
	await _close_dialogue(opening, dlg)

	_check(opening.handle_action(Vector2i(13, 5), Vector2i(13, 6)), "Luigi dresser action consumed")
	_check(dlg._full_text == "Luigi's dresser.", "Luigi dresser text: %s" % dlg._full_text)
	await _close_dialogue(opening, dlg)

	_check(opening.handle_action(Vector2i(5, 5), Vector2i(5, 6)), "light switch action consumed")
	await process_frame

	# --- Door line before talking to Luigi ---
	var ex := {"target_map": 11, "tx": 20, "ty": 18}
	_check(opening.handle_exit(ex) == false, "door shows line before travel")
	guard = 0
	while not dlg.visible and guard < 300:
		await process_frame
		guard += 1
	_check(dlg.visible and dlg._full_text == "Mario,. don't a forget breakfast!", "door line: %s" % dlg._full_text)
	guard = 0
	while (opening._event_active or dlg.visible) and guard < 1200:
		await process_frame
		guard += 1
	_check(not dlg.visible and level._traveling, "door line closes and travel starts")
	level._traveling = false
	level._next_map = -1
	level._next_spawn = Vector2i(-1, -1)

	# --- Luigi talk event ---
	_check(opening.handle_action(Vector2i(31, 6), Vector2i(31, 7)), "Luigi talk consumed")
	_check(level._cutscene_locked, "locked during Luigi talk")
	var said: Array = []
	var seen := {}
	guard = 0
	while not opening.luigi_talk_done and guard < 6000:
		await process_frame
		var m := str(am.last_message)
		if m.begins_with("Luigi: ") and not seen.has(m):
			seen[m] = true
			said.append(m)
		guard += 1
	_check(opening.luigi_talk_done, "Luigi talk finished (frames=%d)" % guard)
	await process_frame
	await physics_frame
	_check(opening._luigi != null and not opening._luigi.visible, "Luigi gone after talk")
	_check(level._cutscene_locked == false, "unlocked after Luigi talk")
	_check(opening._hero_sheet == "charset_mlss_mario.png" and opening._hero_block == 0, "hero back to MLSS_Mario")
	print("    hero anim=%s frame=%d sheet=%s block=%d" % [str(spr.animation), spr.frame, opening._hero_sheet, opening._hero_block])
	for line in said:
		print("    said: ", line.replace("\n", " / "))
	_check(said.size() >= 4, "Luigi talk showed its dialogue lines (%d)" % said.size())
	_check(opening.handle_exit(ex) == true, "door travels straight away after talk")

	print("RESULT: %s (%d failures)" % ["OK" if _fails == 0 else "FAILED", _fails])
	quit(0 if _fails == 0 else 1)
