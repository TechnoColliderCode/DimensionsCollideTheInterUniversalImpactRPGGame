extends Node
## Runtime for SMRPGSS map events compiled by tools/sm2k_port/port_events.py:
## people (talk), enemies (touch battles), item blocks, Pentagle, Blue Rock
## and the end-of-level exit. One instance per level visit.
##
## State that must survive the trip to the battle scene and back lives in
## static vars (switches, vars, items, gold, erased events, battle resume).

const PORT_ROOT: String = "res://assets/port"
const TILE: int = 48
const DIALOGUE_SCENE: String = "res://scenes/ui/dialogue_box.tscn"
const BATTLE_SCENE: String = "res://scenes/battle/battle_scene.tscn"
const HERO_ID: int = 10005
const THIS_ID: int = 10001
## Move direction id -> grid step (0 up, 1 right, 2 down, 3 left).
const DIR_VEC: Dictionary = {0: Vector2i(0, -1), 1: Vector2i(1, 0), 2: Vector2i(0, 1), 3: Vector2i(-1, 0)}

# ---- state shared across scene reloads ----
static var initialized: bool = false
static var switches: Dictionary = {}      # int switch id -> bool
static var vars: Dictionary = {}          # int var id -> int
static var items: Dictionary = {}         # String item id -> count
static var gold: int = 0
static var erased: Dictionary = {}        # "map:event" -> true (this visit)
static var pending_battle: Dictionary = {}  # battle scene reads this in _ready
static var battle_resume: Dictionary = {}   # set by battle scene, read on map load

var _level = null
var _ui_layer: Node = null
var _map_id: int = -1
var _data: Dictionary = {}
var _charsets: Dictionary = {}
var _tiles: Dictionary = {}           # tile id (String) -> {pass, above, img}
var _passage_over: Dictionary = {}    # Vector2i -> passage bits (tile events)
var _tex_cache: Dictionary = {}
var _events: Array[Dictionary] = []
var _by_id: Dictionary = {}
var _busy: bool = false
var _dialogue: Control = null
var _choice_answer: int = -1
var _fade_rect: ColorRect = null


func setup(level: Node, ui_layer: Node) -> void:
	_level = level
	_ui_layer = ui_layer
	_map_id = int(level._map_id)
	_data = _read_json("%s/map_%d/events.json" % [PORT_ROOT, _map_id])
	if _data.is_empty():
		return
	_charsets = _data.get("charsets", {})
	_tiles = _data.get("tiles", {})
	_ensure_state()
	_build_dialogue()
	_build_events()
	_refresh_hud.call_deferred()
	_refresh_all()
	_resume_after_battle.call_deferred()


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}


func _ensure_state() -> void:
	if not initialized:
		initialized = true
		switches.clear()
		vars.clear()
		items.clear()
		gold = 0
		erased.clear()
		var init: Dictionary = _data.get("init", {})
		for s in init.get("switches", []):
			switches[int(s)] = true
		for k in init.get("vars", {}):
			vars[int(k)] = int(init["vars"][k])
	# A fresh visit (no battle resume) resets this map's erased events.
	if battle_resume.is_empty():
		for k in erased.keys():
			if str(k).begins_with("%d:" % _map_id):
				erased.erase(k)


func _build_dialogue() -> void:
	_dialogue = load(DIALOGUE_SCENE).instantiate()
	_dialogue.name = "EventDialogue"
	_dialogue.visible = false
	_ui_layer.add_child(_dialogue)
	_dialogue.choice_selected.connect(_on_choice)


func _on_choice(index: int) -> void:
	_choice_answer = index


## Called by battle_scene.gd when a port battle ends. Sets the static state
## for the reloaded map: resume the event script, or respawn on defeat mode 0.
static func complete_battle(result: String, pc: int, map_id: int, hero: Vector2i, defeat_mode: int) -> void:
	var cfg := pending_battle
	pending_battle = {}
	battle_resume = {}
	var lv = load("res://scripts/levels/port_level.gd")
	lv._next_map = map_id
	if result == "lose" and defeat_mode == 0:
		lv._next_spawn = Vector2i(-1, -1)
	else:
		battle_resume = {
			"map": map_id,
			"event_id": int(cfg.get("event_id", -1)),
			"pc": pc,
			"result": result,
			"defeat_mode": defeat_mode,
		}
		lv._next_spawn = hero


# ---------------------------------------------------------------------------
# Event sprites
# ---------------------------------------------------------------------------

func _cell_pos(x: int, y: int) -> Vector2:
	return Vector2(x * TILE + TILE * 0.5, y * TILE + TILE * 0.5)


func _build_events() -> void:
	_events.clear()
	_by_id.clear()
	_tex_cache.clear()
	for ev in _data.get("events", []):
		var e: Dictionary = {
			"id": int(ev.get("id", 0)),
			"name": str(ev.get("name", "")),
			"x": int(ev.get("x", 0)),
			"y": int(ev.get("y", 0)),
			"pages": ev.get("pages", []),
			"page": -2,
			"node": null,
			"dir_row": 2, "bx": 0, "by": 0,
			"anim_type": 0, "anim_t": 0.0, "anim_col": 1,
			"moving": false,
			"cell_from": Vector2i.ZERO, "cell_to": Vector2i.ZERO,
			"mt": 0.0, "mdur": 0.35,
			"bounce": -1.0,
			"move_clock": randf_range(0.3, 1.0),
			"route_i": 0,
		}
		var node := Sprite2D.new()
		node.name = "Ev%d" % e["id"]
		node.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		node.visible = false
		node.position = _cell_pos(e["x"], e["y"])
		add_child(node)
		e["node"] = node
		_events.append(e)
		_by_id[e["id"]] = e


func _page_ok(cond: Dictionary) -> bool:
	if cond.has("unsupported"):
		return false
	for sw in cond.get("sw", []):
		if bool(switches.get(int(sw[0]), false)) != bool(sw[1]):
			return false
	for v in cond.get("var", []):
		if not _cmp(int(vars.get(int(v[0]), 0)), int(v[2]), int(v[1])):
			return false
	return true


func _active_page_index(e: Dictionary) -> int:
	var pages: Array = e["pages"]
	for i in range(pages.size() - 1, -1, -1):
		if _page_ok(pages[i].get("cond", {})):
			return i
	return -1


func _refresh_event(e: Dictionary) -> void:
	var ei := _active_page_index(e)
	if bool(erased.get("%d:%d" % [_map_id, int(e["id"])], false)):
		ei = -1
	if ei == int(e["page"]):
		return
	e["page"] = ei
	_apply_page_visual(e)


func _refresh_all() -> void:
	for e in _events:
		_refresh_event(e)
	_rebuild_passage()


## Active layer-below tile events (bridges, stairs) replace the map passage of
## their cell with the tile's own passage bits, like RM2k / EasyRPG.
func _rebuild_passage() -> void:
	_passage_over.clear()
	for e in _events:
		if int(e["page"]) < 0:
			continue
		var pg: Dictionary = e["pages"][e["page"]]
		if str(pg.get("sprite", "")) != "" or int(pg.get("index", 0)) <= 0:
			continue
		if int(pg.get("layer", 1)) != 0:
			continue
		var tid := str(int(pg.get("index", 0)))
		if not _tiles.has(tid):
			continue
		var td: Dictionary = _tiles[tid]
		if bool(td.get("above", false)):
			continue
		_passage_over[Vector2i(int(e["x"]), int(e["y"]))] = int(td.get("pass", 0)) & 0x0F


## Passage bits set by a tile event on this cell, or -1 when the map chip rules.
func passage_at(cell: Vector2i) -> int:
	if _passage_over.has(cell):
		return int(_passage_over[cell])
	return -1


func _apply_page_visual(e: Dictionary) -> void:
	var node: Sprite2D = e["node"]
	var ei: int = int(e["page"])
	if ei < 0:
		node.visible = false
		return
	var pg: Dictionary = e["pages"][ei]
	# RM2k animation type: 1/3 = stepping animation on, 2/3 = fixed direction,
	# 4 = fixed graphic, 5 = 4-frame clockwise animation.
	e["anim_type"] = int(pg.get("anim_type", 0))
	e["anim_t"] = 0.0
	e["anim_col"] = 1
	var spr: String = str(pg.get("sprite", ""))
	var idx: int = int(pg.get("index", 0))
	if spr == "":
		# Tile event (bridge, stairs, floor): draw the 16 px chip at 48 px.
		var tkey := "tile_%d" % idx
		if idx > 0 and _tiles.has(str(idx)):
			if not _tex_cache.has(tkey):
				var trel: String = str(_tiles[str(idx)].get("img", ""))
				var tpath := "%s/map_%d/%s" % [PORT_ROOT, _map_id, trel] if trel != "" else ""
				_tex_cache[tkey] = load(tpath) if tpath != "" and ResourceLoader.exists(tpath) else null
			var ttex: Texture2D = _tex_cache[tkey]
			if ttex != null:
				node.texture = ttex
				node.region_enabled = false
				node.scale = Vector2(3.0, 3.0)
				node.offset = Vector2.ZERO
				node.centered = true
				var tl: int = int(pg.get("layer", 1))
				node.z_index = 3 if tl == 2 else (0 if tl == 1 else -1)
				node.modulate = Color(1, 1, 1, 0.55) if bool(pg.get("translucent", false)) else Color(1, 1, 1, 1)
				node.position = _cell_pos(int(e["x"]), int(e["y"]))
				node.visible = true
				return
		node.visible = false
		return
	var tex: Texture2D = null
	if spr != "":
		var key := spr.to_lower()
		if not _tex_cache.has(key):
			var rel: String = str(_charsets.get(key, ""))
			var path := "%s/map_%d/%s" % [PORT_ROOT, _map_id, rel] if rel != "" else ""
			_tex_cache[key] = load(path) if path != "" and ResourceLoader.exists(path) else null
		tex = _tex_cache[key]
	if tex == null:
		node.visible = false
		return
	var bx: int = (idx % 4) * 72
	var by: int = (idx / 4) * 128
	if bx + 72 > tex.get_width() or by + 128 > tex.get_height():
		node.visible = false
		return
	e["bx"] = bx
	e["by"] = by
	e["dir_row"] = clampi(int(pg.get("dir", 2)), 0, 3)
	node.texture = tex
	node.region_enabled = true
	node.scale = Vector2(2.0, 2.0)
	node.offset = Vector2(0.0, -4.0)
	node.centered = true
	var layer: int = int(pg.get("layer", 1))
	node.z_index = 3 if layer == 2 else (0 if layer == 1 else -1)
	node.modulate = Color(1, 1, 1, 0.55) if bool(pg.get("translucent", false)) else Color(1, 1, 1, 1)
	node.position = _cell_pos(int(e["x"]), int(e["y"]))
	node.visible = true
	_update_frame(e, 1)


func _update_frame(e: Dictionary, col: int) -> void:
	var node: Sprite2D = e["node"]
	if not node.visible or not node.region_enabled:
		return
	node.region_rect = Rect2(int(e["bx"]) + col * 24, int(e["by"]) + int(e["dir_row"]) * 32, 24, 32)
	e["anim_col"] = col


## True when the page has the RM2k stepping animation (frames cycle in place).
func _step_anim(e: Dictionary) -> bool:
	var at := int(e.get("anim_type", 0))
	return (at & 1) != 0 or at == 5


## True when the page keeps its facing direction while it moves (RM2k fix direction).
func _dir_fixed(e: Dictionary) -> bool:
	var at := int(e.get("anim_type", 0))
	return (at & 2) != 0 or at == 4


## Set an event's facing row, unless its animation type fixes the direction.
func _set_dir_row(e: Dictionary, row: int) -> void:
	if _dir_fixed(e):
		return
	e["dir_row"] = row
	_update_frame(e, 1)


## Solid events block the hero (layer 0 shadows/floor arrows do not).
func _event_solid(e: Dictionary) -> bool:
	if int(e["page"]) < 0:
		return false
	var pg: Dictionary = e["pages"][e["page"]]
	if bool(pg.get("translucent", false)):
		return false
	if int(pg.get("trigger", 0)) == 2:
		return true
	if int(pg.get("layer", 1)) == 0:
		return false
	return str(pg.get("sprite", "")) != "" or int(pg.get("index", 0)) > 0


# ---------------------------------------------------------------------------
# Hero interaction
# ---------------------------------------------------------------------------

## RM2k OK key (Z/Enter): trigger 0 events on the front tile, then own tile.
func try_action(front: Vector2i, player_cell: Vector2i) -> bool:
	if _events.is_empty():
		return false
	if _busy or (_dialogue != null and _dialogue.visible):
		return true  # swallow input while a script runs
	var ev: Dictionary = _find_action_event(front)
	if ev.is_empty():
		ev = _find_action_event(player_cell)
	if ev.is_empty():
		return false
	start_event(ev, 0)
	return true


func _find_action_event(cell: Vector2i) -> Dictionary:
	for e in _events:
		if int(e["page"]) < 0 or bool(e["moving"]):
			continue
		if int(e["x"]) != cell.x or int(e["y"]) != cell.y:
			continue
		var pg: Dictionary = e["pages"][e["page"]]
		if int(pg.get("trigger", 0)) != 0:
			continue
		if not (pg.get("script", []) as Array).is_empty():
			return e
	return {}


## Called from port_level._can_step. True blocks the hero step. Touch events
## (trigger 2, enemies) start their battle script when touched.
func blocks_step(cell: Vector2i, _dirv: Vector2i) -> bool:
	if _events.is_empty():
		return false
	if _busy:
		return true
	for e in _events:
		if int(e["page"]) < 0 or bool(e["moving"]):
			continue
		if int(e["x"]) != cell.x or int(e["y"]) != cell.y:
			continue
		var pg: Dictionary = e["pages"][e["page"]]
		if int(pg.get("trigger", 0)) == 2:
			start_event(e, 2)
			return true
		if _event_solid(e):
			return true
	return false


## Called from port_level._begin_step after the hero starts moving into target.
func on_hero_step(target: Vector2i) -> void:
	if _busy:
		return
	for e in _events:
		if int(e["page"]) < 0 or bool(e["moving"]):
			continue
		if int(e["x"]) != target.x or int(e["y"]) != target.y:
			continue
		if int(e["pages"][e["page"]].get("trigger", 0)) == 1:
			start_event(e, 1)
			return


func start_event(e: Dictionary, trigger: int) -> void:
	if _busy or int(e["page"]) < 0:
		return
	var pg: Dictionary = e["pages"][e["page"]]
	if int(pg.get("trigger", -1)) != trigger:
		return
	if (pg.get("script", []) as Array).is_empty():
		return
	_busy = true
	_level._cutscene_locked = true
	_run_script(e, int(e["page"]), 0)


func _resume_after_battle() -> void:
	var r: Dictionary = battle_resume
	if r.is_empty():
		return
	battle_resume = {}
	if int(r.get("map", -1)) != _map_id:
		return
	var e: Dictionary = _by_id.get(int(r.get("event_id", -1)), {})
	if e.is_empty():
		return
	var result: String = str(r.get("result", "win"))
	if result == "lose" and int(r.get("defeat_mode", 0)) == 0:
		return  # defeat mode 0: respawn at the map spawn, no script
	if int(e["page"]) < 0:
		return
	_busy = true
	_level._cutscene_locked = true
	_run_script(e, int(e["page"]), int(r.get("pc", 0)))


# ---------------------------------------------------------------------------
# Script interpreter
# ---------------------------------------------------------------------------

func _run_script(e: Dictionary, page_idx: int, start_pc: int) -> void:
	var script: Array = e["pages"][page_idx].get("script", [])
	var pc: int = start_pc
	var guard := 0
	while pc >= 0 and pc < script.size() and guard < 5000:
		guard += 1
		var ins: Dictionary = script[pc]
		var op: String = str(ins.get("op", ""))
		match op:
			"msg":
				await _say(str(ins.get("who", "")), _subst(str(ins.get("text", ""))))
			"choice":
				var idx: int = await _choose(ins)
				var targets: Array = ins.get("targets", [])
				if targets.is_empty():
					break
				idx = clampi(idx, 0, targets.size() - 1)
				pc = int(targets[idx])
				continue
			"if_false":
				if not _eval_cond(ins.get("cond", {})):
					pc = int(ins.get("to", pc + 1))
					continue
			"jmp":
				pc = int(ins.get("to", pc + 1))
				continue
			"sw":
				_apply_switch(ins)
				_refresh_all()
			"var":
				_apply_var(ins)
				_refresh_hud()
			"tp":
				_do_travel(ins)
				return
			"battle":
				_start_battle(e, ins)
				return
			"move":
				await _apply_move(e, ins)
			"wait":
				var wt: float = clampf(float(ins.get("t", 0.0)), 0.0, 2.0)
				if wt > 0.0:
					await get_tree().create_timer(wt).timeout
			"fade":
				await _fade(bool(ins.get("hide", false)))
			"erase":
				erased["%d:%d" % [_map_id, int(e["id"])]] = true
				_refresh_event(e)
			"gold":
				_apply_gold(ins)
				_refresh_hud()
			"item":
				_apply_item(ins)
				_refresh_hud()
			_:
				pass
		pc += 1
	_busy = false
	_level._cutscene_locked = false
	_refresh_all()


func _say(who: String, text: String) -> void:
	var line: Array[Dictionary] = [{"name": who, "text": text, "portrait": null}]
	_dialogue.start_dialogue(line)
	await _dialogue.dialogue_finished


func _choose(ins: Dictionary) -> int:
	_choice_answer = -1
	var opts: Array = ins.get("options", [])
	var seq: Array[Dictionary] = [{"name": "", "text": "", "choices": opts, "portrait": null}]
	_dialogue.start_dialogue(seq)
	await _dialogue.dialogue_finished
	if _choice_answer >= 0:
		return _choice_answer
	var cancel := int(ins.get("cancel", 0))
	if cancel >= 0 and cancel < opts.size():
		return cancel
	return opts.size() - 1


func _subst(text: String) -> String:
	var out := ""
	var rest := text
	while true:
		var i := rest.find("{v:")
		if i < 0:
			out += rest
			break
		out += rest.substr(0, i)
		var j := rest.find("}", i)
		if j < 0:
			out += rest.substr(i)
			break
		var id := int(rest.substr(i + 3, j - i - 3))
		out += str(int(vars.get(id, 0)))
		rest = rest.substr(j + 1)
	return out


func _cmp(a: int, b: int, cmp: int) -> bool:
	match cmp:
		0: return a == b
		1: return a >= b
		2: return a <= b
		3: return a > b
		4: return a < b
		5: return a != b
	return false


func _eval_cond(cond: Dictionary) -> bool:
	var k := str(cond.get("k", ""))
	if k == "sw":
		return bool(switches.get(int(cond.get("id", 0)), false)) == bool(cond.get("on", true))
	if k == "var":
		var a := int(vars.get(int(cond.get("id", 0)), 0))
		var b := int(cond.get("val", 0))
		if int(cond.get("vt", 0)) == 1:
			b = int(vars.get(b, 0))
		return _cmp(a, b, int(cond.get("cmp", 0)))
	return false  # timers, decision key and other unsupported checks


func _apply_switch(ins: Dictionary) -> void:
	var a := int(ins.get("a", 0))
	var b := int(ins.get("b", a))
	var m := int(ins.get("m", 0))
	for sid in range(a, b + 1):
		var cur := bool(switches.get(sid, false))
		match m:
			0: switches[sid] = true
			1: switches[sid] = false
			2: switches[sid] = not cur
			_: pass


func _apply_var(ins: Dictionary) -> void:
	var a := int(ins.get("a", 0))
	var b := int(ins.get("b", a))
	var t := int(ins.get("t", 0))
	var m := int(ins.get("m", 0))
	var val := 0
	if t == 0:
		val = int(ins.get("v", 0))
	elif t == 1:
		val = int(vars.get(int(ins.get("v", 0)), 0))
	elif t == 3:
		val = randi_range(int(ins.get("v", 0)), int(ins.get("v2", ins.get("v", 0))))
	for vid in range(a, b + 1):
		var cur := int(vars.get(vid, 0))
		match m:
			0: cur = val
			1: cur += val
			2: cur -= val
			3: cur *= val
			4: if val != 0: cur = int(cur / val)
			5: if val != 0: cur = cur % val
			_: pass
		vars[vid] = cur


func _apply_gold(ins: Dictionary) -> void:
	var amount := int(ins.get("v", 0))
	if int(ins.get("t", 0)) == 1:
		amount = int(vars.get(amount, 0))
	if int(ins.get("m", 0)) == 0:
		gold += amount
	else:
		gold -= amount
	gold = maxi(0, gold)


func _apply_item(ins: Dictionary) -> void:
	var iid := str(int(ins.get("id", 0)))
	var n: int = maxi(1, int(ins.get("n", 1)))
	if int(ins.get("m", 0)) == 0:
		items[iid] = int(items.get(iid, 0)) + n
	else:
		items[iid] = maxi(0, int(items.get(iid, 0)) - n)
		if int(items[iid]) <= 0:
			items.erase(iid)


func _item_total() -> int:
	var total := 0
	for k in items:
		total += int(items[k])
	return total


func _refresh_hud() -> void:
	if _level == null or _level._info_label == null:
		return
	var base := str(_level._info_label.text)
	var cut := base.find(" | Gold:")
	if cut >= 0:
		base = base.substr(0, cut)
	_level._info_label.text = "%s | Gold: %d | Items: %d | Pentagles: %d" % [base, gold, _item_total(), int(vars.get(36, 0))]


func _do_travel(ins: Dictionary) -> void:
	_level._travel({
		"target_map": int(ins.get("map", -1)),
		"tx": int(ins.get("x", 1)),
		"ty": int(ins.get("y", 1)),
	})


func _start_battle(e: Dictionary, ins: Dictionary) -> void:
	var hero: Vector2i = _level._hero_cell()
	pending_battle = {
		"troop": int(ins.get("troop", 0)),
		"bg": str(ins.get("bg", "")),
		"escape": int(ins.get("escape", 0)),
		"defeat": int(ins.get("defeat", 0)),
		"map_id": _map_id,
		"event_id": int(e["id"]),
		"win_pc": int(ins.get("win", 0)),
		"esc_pc": int(ins.get("esc", 0)),
		"def_pc": int(ins.get("def", 0)),
		"hero_x": hero.x,
		"hero_y": hero.y,
	}
	get_tree().change_scene_to_file(BATTLE_SCENE)


func _fade_rect_get() -> ColorRect:
	if _fade_rect == null or not is_instance_valid(_fade_rect):
		_fade_rect = ColorRect.new()
		_fade_rect.name = "EventFade"
		_fade_rect.color = Color(0, 0, 0, 1)
		_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_ui_layer.add_child(_fade_rect)
		_fade_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_fade_rect.visible = false
	return _fade_rect


func _fade(hide: bool) -> void:
	var r := _fade_rect_get()
	if hide:
		r.visible = true
		r.modulate.a = 1.0
		await get_tree().process_frame
	else:
		r.visible = true
		var tw := create_tween()
		tw.tween_property(r, "modulate:a", 0.0, 0.2)
		await tw.finished
		r.visible = false
		r.modulate.a = 1.0


# ---------------------------------------------------------------------------
# Movement (scripted move routes and automatic NPC/enemy movement)
# ---------------------------------------------------------------------------

func _dir_bit(v: Vector2i) -> int:
	if v.x > 0:
		return 4
	if v.x < 0:
		return 2
	if v.y > 0:
		return 1
	return 8


func _can_event_step(e: Dictionary, dirv: Vector2i) -> bool:
	var from := Vector2i(int(e["x"]), int(e["y"]))
	var cell := from + dirv
	if cell.x < 0 or cell.y < 0 or cell.x >= int(_level._width) or cell.y >= int(_level._height):
		return false
	if _level._passage.size() == int(_level._height):
		if (_level._passage_at(from) & _dir_bit(dirv)) == 0:
			return false
		if (_level._passage_at(cell) & _dir_bit(-dirv)) == 0:
			return false
	elif str(_level._blocked[cell.y])[cell.x] == "1":
		return false
	if _level._hero_cell() == cell:
		return false
	for o in _events:
		if o == e or int(o["page"]) < 0 or not _event_solid(o):
			continue
		if int(o["x"]) == cell.x and int(o["y"]) == cell.y:
			return false
	return true


func _start_event_move(e: Dictionary, dirv: Vector2i, dur: float) -> void:
	e["cell_from"] = Vector2i(int(e["x"]), int(e["y"]))
	e["cell_to"] = (e["cell_from"] as Vector2i) + dirv
	e["mt"] = 0.0
	e["mdur"] = dur
	e["moving"] = true


func _try_auto_step(e: Dictionary, dir: int) -> bool:
	var dirv: Vector2i = DIR_VEC.get(dir, Vector2i.ZERO)
	if dirv == Vector2i.ZERO or not _can_event_step(e, dirv):
		return false
	_start_event_move(e, dirv, 0.35)
	return true


func _event_step(e: Dictionary, dirv: Vector2i) -> void:
	if bool(e["moving"]) or float(e["bounce"]) >= 0.0:
		return
	if not _can_event_step(e, dirv):
		return
	_start_event_move(e, dirv, 0.32)
	while bool(e["moving"]) and is_instance_valid(e["node"]):
		await get_tree().process_frame


func _bounce(e: Dictionary) -> void:
	e["bounce"] = 0.0
	while float(e["bounce"]) >= 0.0 and is_instance_valid(e["node"]):
		await get_tree().process_frame


func _apply_move(e: Dictionary, ins: Dictionary) -> void:
	var target_id := int(ins.get("target", THIS_ID))
	var route: Array = ins.get("route", [])
	if target_id == HERO_ID:
		# Hero animation only (face, jump, graphic change): short pause.
		await get_tree().create_timer(0.15).timeout
		return
	var target: Dictionary = e if target_id == THIS_ID else _by_id.get(target_id, {})
	if target.is_empty():
		return
	for cmd in route:
		var c := int(cmd[0]) if (cmd as Array).size() > 0 else 0
		if c >= 0 and c <= 3:
			_set_dir_row(target, c)
			await _event_step(target, DIR_VEC[c])
		elif c >= 12 and c <= 15:
			_set_dir_row(target, c - 12)
		elif c == 24 or c == 25:
			await _bounce(target)


func _process(delta: float) -> void:
	if _events.is_empty():
		return
	for e in _events:
		var node: Sprite2D = e["node"]
		if bool(e["moving"]):
			e["mt"] = float(e["mt"]) + delta
			var t: float = clampf(float(e["mt"]) / float(e["mdur"]), 0.0, 1.0)
			var from := _cell_pos((e["cell_from"] as Vector2i).x, (e["cell_from"] as Vector2i).y)
			var to := _cell_pos((e["cell_to"] as Vector2i).x, (e["cell_to"] as Vector2i).y)
			node.position = from.lerp(to, t)
			_update_frame(e, [0, 1, 2, 1][int(t * 4.0) % 4])
			if t >= 1.0:
				e["moving"] = false
				e["x"] = (e["cell_to"] as Vector2i).x
				e["y"] = (e["cell_to"] as Vector2i).y
				node.position = to
				_update_frame(e, 1)
		# Jump bounce (blocks, hopping NPCs).
		if float(e["bounce"]) >= 0.0:
			e["bounce"] = float(e["bounce"]) + delta
			var bt: float = float(e["bounce"]) / 0.4
			if bt >= 1.0:
				e["bounce"] = -1.0
				node.position = _cell_pos(int(e["x"]), int(e["y"]))
			else:
				node.position = _cell_pos(int(e["x"]), int(e["y"])) + Vector2(0, -sin(bt * PI) * 22.0)
		# RM2k stepping animation: characters with "enable step" (Toads, Goombas,
		# animated switches) cycle frames while they stand still.
		if int(e["page"]) >= 0 and node != null and node.visible and not bool(e["moving"]) and _step_anim(e):
			e["anim_t"] = float(e["anim_t"]) + delta
			var seq: Array = [0, 1, 2, 3] if int(e["anim_type"]) == 5 else [0, 1, 2, 1]
			var scol: int = int(seq[int(float(e["anim_t"]) / 0.16) % 4])
			if scol != int(e["anim_col"]):
				e["anim_col"] = scol
				_update_frame(e, scol)
		if _busy or int(e["page"]) < 0 or bool(e["moving"]) or float(e["bounce"]) >= 0.0 or node == null or not node.visible:
			continue
		var pg: Dictionary = e["pages"][e["page"]]
		var mt := int(pg.get("move_type", 0))
		if mt == 0:
			continue
		e["move_clock"] = float(e["move_clock"]) - delta
		if float(e["move_clock"]) > 0.0:
			continue
		var freq: float = clampf(float(pg.get("move_freq", 3)), 1.0, 8.0)
		e["move_clock"] = lerpf(1.8, 0.35, (freq - 1.0) / 7.0)
		_auto_move(e, pg, mt)


func _auto_move(e: Dictionary, pg: Dictionary, mt: int) -> void:
	if mt == 1:
		var dirs := [0, 1, 2, 3]
		_try_auto_step(e, int(dirs[randi() % 4]))
	elif mt == 2:
		var row := int(e["dir_row"])
		if row != 0 and row != 2:
			row = 2 if randi() % 2 == 0 else 0
		_set_dir_row(e, row)
		if not _try_auto_step(e, row):
			row = 2 if row == 0 else 0
			_set_dir_row(e, row)
			_try_auto_step(e, row)
	elif mt == 3:
		var row := int(e["dir_row"])
		if row != 1 and row != 3:
			row = 1 if randi() % 2 == 0 else 3
		_set_dir_row(e, row)
		if not _try_auto_step(e, row):
			row = 3 if row == 1 else 1
			_set_dir_row(e, row)
			_try_auto_step(e, row)
	elif mt == 6:
		var route: Array = pg.get("route", [])
		if route.is_empty():
			return
		var i := int(e["route_i"]) % route.size()
		e["route_i"] = (i + 1) % route.size()
		var cmd: Dictionary = route[i]
		var c := int(cmd.get("c", 0))
		if c >= 0 and c <= 3:
			_set_dir_row(e, c)
			_try_auto_step(e, c)
		elif c >= 12 and c <= 15:
			_set_dir_row(e, c - 12)
		elif c == 24 or c == 25:
			e["bounce"] = 0.0
		elif c == 23:
			e["move_clock"] = float(e["move_clock"]) + 0.5
