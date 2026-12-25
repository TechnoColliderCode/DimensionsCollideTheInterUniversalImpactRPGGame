extends Control
## SMRPGSS (RPG Maker 2003) battle system, ported to Godot.
## Gauge-style ATB battle: party faces with HP/SP/ATB gauges, enemies on the
## SMRPGSS backdrop, commands and stats straight from RPG_RT.edb
## (compiled to assets/port/battle_data.json by tools/sm2k_port/port_battle.py).

const PORT_EVENTS = preload("res://scripts/levels/port_events.gd")
const BATTLE_DATA: String = "res://assets/port/battle_data.json"
const BATTLE_DIR: String = "res://assets/port/battle/"
## Looped music played during battles.
const BATTLE_MUSIC: String = "res://assets/audio/31 Come On!.mp3"
## Same character face icons as the dialogue box (Mario, Luigi).
const DIALOGUE_FACES: Dictionary = {
	"Mario": preload("res://assets/sprites/characters/mario/overworld/face/Actor1 (2).png"),
	"Luigi": preload("res://assets/sprites/characters/luigi/overworld/face/Actor1 (2).png"),
}
const STAGE_W: float = 640.0
const STAGE_H: float = 360.0
const ATB_MAX: float = 1000.0
const PARTY_Y: float = 262.0
const MENU_BOTTOM: float = 258.0
## Game-over screen: FAILED banner, Continue? prompt and countdown.
const FAILED_IMAGE: String = "res://assets/ui/failed.png"
const FAIL_SECONDS: float = 20.0
## Fail screen music: FAILED banner and the Continue? prompt.
const FAILED_MUSIC: String = "res://assets/audio/You Failed!.mp3"
const CONTINUE_MUSIC: String = "res://assets/audio/Continue.mp3"
## Game Over image and music when the player picks No on Continue?.
const GAME_OVER_IMAGE: String = "res://assets/ui/game_over.png"
const GAME_OVER_MUSIC: String = "res://assets/audio/Game Over.mp3"

enum State { BUSY, ATB, MENU, END }


## RPG Maker XP windowskin look: blue gradient window with a white rounded
## border and a translucent white selection bar.
class XPWindow extends Control:
	var rows: Array = []
	var title: String = ""
	var horizontal: bool = false
	var font_size: int = 15

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		var base := StyleBoxFlat.new()
		base.bg_color = Color(0.07, 0.17, 0.46, 0.90)
		base.border_color = Color(0.82, 0.91, 1.0, 0.95)
		base.set_border_width_all(2)
		base.set_corner_radius_all(6)
		draw_style_box(base, Rect2(0, 0, w, h))
		var gloss := StyleBoxFlat.new()
		gloss.bg_color = Color(0.26, 0.45, 0.82, 0.50)
		gloss.corner_radius_top_left = 5
		gloss.corner_radius_top_right = 5
		gloss.corner_radius_bottom_left = 0
		gloss.corner_radius_bottom_right = 0
		draw_style_box(gloss, Rect2(2, 2, w - 4, maxf(2.0, h * 0.5 - 2.0)))
		var font: Font = get_theme_default_font()
		var text_col := Color(1, 1, 1, 1)
		var shadow_col := Color(0.02, 0.04, 0.12, 0.85)
		if horizontal:
			var n: int = maxi(1, rows.size())
			var pad: float = 8.0
			var cell_w: float = (w - pad * 2.0) / float(n)
			for i in rows.size():
				var r: Dictionary = rows[i]
				var cx: float = pad + cell_w * float(i)
				if bool(r.get("selected", false)):
					_draw_cursor(Rect2(cx + 1.0, 4.0, cell_w - 2.0, h - 8.0))
				var label: String = str(r.get("label", ""))
				var ts: Vector2 = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
				var tx: float = cx + (cell_w - ts.x) * 0.5
				var ty: float = h * 0.5 + ts.y * 0.33
				draw_string(font, Vector2(tx + 1.0, ty + 1.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, shadow_col)
				draw_string(font, Vector2(tx, ty), label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, text_col)
		else:
			var y: float = 6.0
			if title != "":
				draw_string(font, Vector2(13.0, y + 14.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.72, 0.86, 1.0, 1.0))
				y += 20.0
			for i in rows.size():
				var r: Dictionary = rows[i]
				if bool(r.get("selected", false)):
					_draw_cursor(Rect2(4.0, y, w - 8.0, 24.0))
				var label: String = str(r.get("label", ""))
				var ty: float = y + 17.0
				draw_string(font, Vector2(13.0, ty + 1.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, shadow_col)
				draw_string(font, Vector2(12.0, ty), label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, text_col)
				y += 26.0

	func _draw_cursor(rect: Rect2) -> void:
		var cur := StyleBoxFlat.new()
		cur.bg_color = Color(1, 1, 1, 0.38)
		cur.border_color = Color(1, 1, 1, 0.95)
		cur.set_border_width_all(1)
		cur.set_corner_radius_all(4)
		draw_style_box(cur, rect)

var state: int = State.BUSY
var _is_port: bool = false
var _port_cfg: Dictionary = {}
var _escape_allowed: bool = true
var _backdrop_name: String = "plain"
var _battle_over: bool = false
var _busy: bool = false
var _turn: int = 0
var _pages_done: Dictionary = {}

var data: Dictionary = {}
var actors_db: Dictionary = {}
var classes_db: Dictionary = {}
var skills_db: Dictionary = {}
var items_db: Dictionary = {}
var enemies_db: Dictionary = {}
var troops_db: Dictionary = {}
var commands_db: Dictionary = {}
var battler_animations_db: Dictionary = {}
var battler_rows_db: Dictionary = {}
## RM2k battle animations (attack/skill effect frames, cell sheets, SE).
var animations_db: Dictionary = {}
var _actor_anim_t: float = 0.0

var party: Array[BattleActor] = []
var enemies: Array[BattleEnemy] = []
var _troop_pages: Array = []

var _active_actor: BattleActor = null
var _menu_mode: String = ""
var _menu_items: Array = []
var _menu_idx: int = 0
var _ctx: Dictionary = {}
var _pending_ctx: Dictionary = {}
var _ally_cursor_idx: int = -1

var _msg_wait: float = 0.0

# --- UI nodes ---
var _stage: Control = null
var _bg: TextureRect = null
var _enemy_layer: Control = null
var _actor_layer: Control = null
var _anim_layer: Control = null
var _anim_tex_cache: Dictionary = {}
var _anim_se_cache: Dictionary = {}
var _enemy_cursor: Label = null
var _party_layer: Control = null
var _msg_panel: Panel = null
var _msg_label: Label = null
var _menu_panel: XPWindow = null
var _black_fade: ColorRect = null
var _party_slots: Array[Dictionary] = []
var _music_player: AudioStreamPlayer = null
var _fail_dim: ColorRect = null
var _fail_image: TextureRect = null
var _fail_panel: Panel = null
var _fail_prompt: Label = null
var _fail_yes: Label = null
var _fail_no: Label = null
var _fail_active: bool = false
var _fail_idx: int = 0
var _fail_choice: int = -1
var _fail_time: float = 0.0
var _fail_flash_t: float = 0.0
var _fail_music: AudioStreamPlayer = null
var _continue_music: AudioStreamPlayer = null
var _gameover_image: TextureRect = null


func _ready() -> void:
	_load_data()
	_is_port = not PORT_EVENTS.pending_battle.is_empty()
	if _is_port:
		_port_cfg = PORT_EVENTS.pending_battle.duplicate(true)
		_setup_port_data()
	else:
		_setup_test_data()
	_build_ui()
	_build_enemy_sprites()
	_build_actor_sprites()
	_build_party_ui()
	get_viewport().size_changed.connect(_layout_stage)
	_layout_stage()
	_start_battle_music()
	_begin_battle()


## Looped battle music.
func _start_battle_music() -> void:
	if not ResourceLoader.exists(BATTLE_MUSIC):
		return
	var stream = load(BATTLE_MUSIC)
	if stream is AudioStreamMP3:
		stream.loop = true
	_music_player = AudioStreamPlayer.new()
	_music_player.name = "BattleMusic"
	_music_player.stream = stream
	add_child(_music_player)
	_music_player.play()


## One-shot music player for the fail screen.
func _make_fail_music(path: String) -> AudioStreamPlayer:
	if not ResourceLoader.exists(path):
		return null
	var stream = load(path)
	if not (stream is AudioStream):
		return null
	var pl := AudioStreamPlayer.new()
	pl.stream = stream
	add_child(pl)
	return pl


# ---------------------------------------------------------------------------
# Data loading
# ---------------------------------------------------------------------------

func _load_data() -> void:
	if FileAccess.file_exists(BATTLE_DATA):
		var f := FileAccess.open(BATTLE_DATA, FileAccess.READ)
		if f != null:
			var parsed = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				data = parsed
	actors_db = data.get("actors", {})
	classes_db = data.get("classes", {})
	skills_db = data.get("skills", {})
	items_db = data.get("items", {})
	enemies_db = data.get("enemies", {})
	troops_db = data.get("troops", {})
	commands_db = data.get("commands", {})
	battler_animations_db = data.get("battler_animations", {})
	animations_db = data.get("animations", {})
	battler_rows_db = {}
	var rows_raw: Dictionary = data.get("battler_rows", {})
	for rk in rows_raw.keys():
		var int_rows: Array = []
		for rv in rows_raw[rk]:
			int_rows.append(int(rv))
		battler_rows_db[str(rk)] = int_rows
	# Store each skill id inside its entry (needed for Specials effects).
	for sk_id in skills_db.keys():
		skills_db[sk_id]["id"] = int(sk_id)


func _param(ps: Dictionary, tag: String, idx: int, fallback: int) -> int:
	var arr: Array = ps.get(tag, [])
	if arr.is_empty():
		return fallback
	var i: int = clampi(idx, 0, arr.size() - 1)
	return int(arr[i])


func _make_actor(aid: int) -> BattleActor:
	var a: Dictionary = actors_db.get(str(aid), {})
	if a.is_empty():
		return null
	var lvl: int = maxi(1, int(a.get("level", 1)))
	var idx: int = lvl - 1
	var ps: Dictionary = a.get("params", {})
	var act := BattleActor.new()
	act.id = aid
	act.level = lvl
	act.display_name = str(a.get("name", "Hero"))
	act.max_hp = maxi(1, _param(ps, "maxhp", idx, 10))
	act.hp = act.max_hp
	act.max_sp = _param(ps, "maxsp", idx, 0)
	act.sp = act.max_sp
	act.atk = _param(ps, "attack", idx, 1)
	act.dfn = _param(ps, "defense", idx, 0)
	act.spi = _param(ps, "spirit", idx, 0)
	act.agi = _param(ps, "agility", idx, 1)
	act.crit = bool(a.get("critical_hit", false))
	act.crit_chance = int(a.get("critical_hit_chance", 0))
	act.face_index = int(a.get("face_index", 0))
	act.battle_x = int(a.get("battle_x", 220))
	act.battle_y = int(a.get("battle_y", 120))
	act.battler_animation = int(a.get("battler_animation", 0))
	act.unarmed_animation = int(a.get("unarmed_animation", 1))
	var ba: Dictionary = battler_animations_db.get(str(act.battler_animation), {})
	var ba_poses: Array = ba.get("poses", [])
	if not ba_poses.is_empty():
		var idle: Dictionary = ba_poses[0]
		act.battler_name = str(idle.get("battler_name", ""))
		act.battler_index = int(idle.get("battler_index", 0))
	var cls: Dictionary = classes_db.get(str(int(a.get("class_id", 0))), {})
	act.commands = []
	for cid in cls.get("commands", [7, 2, 3, 4, 5]):
		act.commands.append(int(cid))
	# SMRPGSS stores the Specials in the class learnings as [level, skill_id].
	# There is no level-up system yet, so every class Special is known from the
	# start. SP is raised to the value for the level of the last Special, so the
	# party can pay for all of them.
	act.skill_ids = []
	var last_learn_lvl: int = lvl
	for pair in cls.get("learnings", []):
		act.skill_ids.append(int(pair[1]))
		last_learn_lvl = maxi(last_learn_lvl, int(pair[0]))
	if not act.skill_ids.is_empty():
		act.max_sp = maxi(act.max_sp, _param(ps, "maxsp", last_learn_lvl - 1, act.max_sp))
		act.sp = act.max_sp
	return act


func _make_enemy(eid: int, x: int, y: int, index: int) -> BattleEnemy:
	var t: Dictionary = enemies_db.get(str(eid), {})
	if t.is_empty():
		return null
	var e := BattleEnemy.new()
	e.id = eid
	e.index = index
	e.display_name = str(t.get("name", "Enemy"))
	e.max_hp = maxi(1, int(t.get("hp", 1)))
	e.hp = e.max_hp
	e.max_sp = int(t.get("sp", 0))
	e.sp = e.max_sp
	e.atk = int(t.get("attack", 0))
	e.dfn = int(t.get("defense", 0))
	e.spi = int(t.get("spirit", 0))
	e.agi = int(t.get("agility", 1))
	e.crit = bool(t.get("critical_hit", false))
	e.crit_chance = int(t.get("critical_hit_chance", 0))
	e.miss = bool(t.get("miss", false))
	e.exp = int(t.get("exp", 0))
	e.gold = int(t.get("gold", 0))
	e.drop_id = int(t.get("drop_id", 0))
	e.drop_prob = int(t.get("drop_prob", 0))
	e.battler_name = str(t.get("battler_name", ""))
	e.battler_hue = int(t.get("battler_hue", 0))
	e.unarmed_animation = int(t.get("unarmed_animation", 1))
	e.actions = t.get("actions", [])
	e.x = x
	e.y = y
	return e


func _setup_port_data() -> void:
	party.clear()
	enemies.clear()
	_troop_pages = []
	_backdrop_name = "plain"
	for aid in [1, 2]:
		var a := _make_actor(aid)
		if a != null:
			party.append(a)
	_escape_allowed = int(_port_cfg.get("escape", 0)) != 0
	var tid: int = int(_port_cfg.get("troop", 0))
	var tr: Dictionary = troops_db.get(str(tid), {})
	var mems: Array = tr.get("members", [])
	for i in mems.size():
		var m: Dictionary = mems[i]
		var e := _make_enemy(int(m.get("enemy", 0)), int(m.get("x", 40)), int(m.get("y", 100)), i)
		if e != null:
			e.invisible = bool(m.get("invisible", false))
			enemies.append(e)
	_troop_pages = tr.get("pages", [])
	var bgs: String = str(_port_cfg.get("bg", "")).strip_edges().to_lower()
	if bgs != "":
		_backdrop_name = bgs


func _setup_test_data() -> void:
	party.clear()
	enemies.clear()
	_troop_pages = []
	_turn = 0
	for aid in [1, 2]:
		var a := _make_actor(aid)
		if a != null:
			party.append(a)
	_escape_allowed = true
	_backdrop_name = "plain"
	var tr: Dictionary = troops_db.get("366", {})
	var mems: Array = tr.get("members", [])
	for i in mems.size():
		var m: Dictionary = mems[i]
		var e := _make_enemy(int(m.get("enemy", 0)), int(m.get("x", 40)), int(m.get("y", 100)), i)
		if e != null:
			enemies.append(e)
	if enemies.is_empty():
		var e1 := _make_enemy(2, 56, 108, 0)
		var e2 := _make_enemy(2, 88, 136, 1)
		if e1 != null:
			enemies.append(e1)
		if e2 != null:
			enemies.append(e2)
	# Test mode does not run troop event pages (they touch shared port state).
	_troop_pages = []


# ---------------------------------------------------------------------------
# UI construction
# ---------------------------------------------------------------------------

func _make_box(bg: Color, border: Color, bw: int = 2, radius: int = 4) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = bg
	st.border_color = border
	st.set_border_width_all(bw)
	st.set_corner_radius_all(radius)
	return st


func _load_backdrop(bg_name: String) -> Texture2D:
	var n: String = bg_name.to_lower()
	for cand in [n, "plain"]:
		var p: String = BATTLE_DIR + "backdrop/" + cand + ".png"
		if ResourceLoader.exists(p):
			return load(p) as Texture2D
	return null


func _load_monster(battler: String) -> Texture2D:
	if battler == "":
		return null
	var p: String = BATTLE_DIR + "monster/" + battler.to_lower() + ".png"
	if ResourceLoader.exists(p):
		return load(p) as Texture2D
	return null


## BattleCharSet frame: 3x8 grid of 48x48. `row` is the pose row
## (BattlerAnimationPose.battler_index, as EasyRPG draws it), `col` is the
## animation frame (0..2).
func _make_battler_frame(battler: String, row: int, col: int = 0) -> Texture2D:
	if battler == "":
		return null
	var key: String = battler.to_lower()
	var solid: Array = battler_rows_db.get(key, [])
	if not solid.has(row):
		return null
	var p: String = BATTLE_DIR + "battler/" + key + ".png"
	if not ResourceLoader.exists(p):
		return null
	var sheet: Texture2D = load(p) as Texture2D
	if sheet == null:
		return null
	var at := AtlasTexture.new()
	at.atlas = sheet
	at.region = Rect2(clampi(col, 0, 2) * 48, row * 48, 48, 48)
	return at


func _make_face(index: int, face_name: String = "") -> Texture2D:
	var dialogue_face: Texture2D = DIALOGUE_FACES.get(face_name.strip_edges(), null)
	if dialogue_face != null:
		return dialogue_face
	var p: String = BATTLE_DIR + "faces/mlfaces.png"
	if not ResourceLoader.exists(p):
		return null
	var atlas := load(p) as Texture2D
	if atlas == null:
		return null
	var at := AtlasTexture.new()
	at.atlas = atlas
	var col: int = index % 4
	var row: int = int(index / 4) % 4
	at.region = Rect2(col * 48, row * 48, 48, 48)
	return at


func _build_ui() -> void:
	_stage = Control.new()
	_stage.name = "Stage"
	_stage.size = Vector2(STAGE_W, STAGE_H)
	_stage.clip_contents = true
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_stage)

	_bg = TextureRect.new()
	_bg.name = "Backdrop"
	_bg.position = Vector2.ZERO
	_bg.size = Vector2(STAGE_W, STAGE_H)
	_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_bg.stretch_mode = TextureRect.STRETCH_SCALE
	_bg.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg.texture = _load_backdrop(_backdrop_name)
	_stage.add_child(_bg)
	if _bg.texture == null:
		var bg_fill := ColorRect.new()
		bg_fill.color = Color(0.05, 0.05, 0.12)
		bg_fill.size = Vector2(STAGE_W, STAGE_H)
		bg_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_stage.add_child(bg_fill)

	_enemy_layer = Control.new()
	_enemy_layer.name = "EnemyLayer"
	_enemy_layer.size = Vector2(STAGE_W, STAGE_H)
	_enemy_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_enemy_layer)

	_actor_layer = Control.new()
	_actor_layer.name = "ActorLayer"
	_actor_layer.size = Vector2(STAGE_W, STAGE_H)
	_actor_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_actor_layer)

	# Battle animation overlay (attack/skill effects), above battlers, below HUD.
	_anim_layer = Control.new()
	_anim_layer.name = "AnimLayer"
	_anim_layer.size = Vector2(STAGE_W, STAGE_H)
	_anim_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_anim_layer)

	_party_layer = Control.new()
	_party_layer.name = "PartyLayer"
	_party_layer.size = Vector2(STAGE_W, STAGE_H)
	_party_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_party_layer)

	_msg_panel = Panel.new()
	_msg_panel.name = "MessagePanel"
	_msg_panel.position = Vector2(10, 6)
	_msg_panel.size = Vector2(620, 50)
	_msg_panel.add_theme_stylebox_override("panel", _make_box(Color(0.03, 0.05, 0.16, 0.88), Color(0.85, 0.88, 1.0), 2, 4))
	_msg_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_msg_panel)

	_msg_label = Label.new()
	_msg_label.name = "MessageLabel"
	_msg_label.position = Vector2(12, 8)
	_msg_label.size = Vector2(596, 36)
	_msg_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_msg_label.add_theme_font_size_override("font_size", 13)
	_msg_label.add_theme_color_override("font_color", Color(1, 1, 1))
	_msg_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_msg_label.add_theme_constant_override("outline_size", 2)
	_msg_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_msg_panel.add_child(_msg_label)
	_msg_panel.visible = false

	_menu_panel = XPWindow.new()
	_menu_panel.name = "MenuPanel"
	_menu_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_panel.size = Vector2(STAGE_W - 16.0, 44.0)
	_menu_panel.visible = false
	_stage.add_child(_menu_panel)

	_build_fail_ui()

	_black_fade = ColorRect.new()
	_black_fade.name = "BlackFade"
	_black_fade.color = Color(0, 0, 0, 1)
	_black_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_black_fade)
	_black_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Game-over overlay: dark layer, FAILED banner and the Continue? prompt.
func _build_fail_ui() -> void:
	_fail_dim = ColorRect.new()
	_fail_dim.name = "FailDim"
	_fail_dim.position = Vector2.ZERO
	_fail_dim.size = Vector2(STAGE_W, STAGE_H)
	_fail_dim.color = Color(0, 0, 0, 0.62)
	_fail_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fail_dim.visible = false
	_stage.add_child(_fail_dim)

	_fail_image = TextureRect.new()
	_fail_image.name = "FailImage"
	_fail_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_fail_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_fail_image.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_fail_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fail_image.size = Vector2(304, 114)
	_fail_image.visible = false
	if ResourceLoader.exists(FAILED_IMAGE):
		_fail_image.texture = load(FAILED_IMAGE) as Texture2D
	_stage.add_child(_fail_image)

	_fail_panel = Panel.new()
	_fail_panel.name = "FailPanel"
	_fail_panel.position = Vector2(190, 250)
	_fail_panel.size = Vector2(260, 88)
	_fail_panel.add_theme_stylebox_override("panel", _make_box(Color(0.03, 0.05, 0.16, 0.92), Color(0.85, 0.88, 1.0), 2, 4))
	_fail_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fail_panel.visible = false
	_stage.add_child(_fail_panel)

	_fail_prompt = Label.new()
	_fail_prompt.position = Vector2(0, 8)
	_fail_prompt.size = Vector2(260, 26)
	_fail_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fail_prompt.add_theme_font_size_override("font_size", 16)
	_fail_prompt.add_theme_color_override("font_color", Color(1, 1, 1))
	_fail_prompt.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_fail_prompt.add_theme_constant_override("outline_size", 2)
	_fail_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fail_panel.add_child(_fail_prompt)

	_fail_yes = Label.new()
	_fail_yes.text = "Yes"
	_fail_yes.position = Vector2(36, 48)
	_fail_yes.size = Vector2(80, 28)
	_fail_yes.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fail_yes.add_theme_font_size_override("font_size", 19)
	_fail_yes.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_fail_yes.add_theme_constant_override("outline_size", 2)
	_fail_panel.add_child(_fail_yes)

	_fail_no = Label.new()
	_fail_no.text = "No"
	_fail_no.position = Vector2(144, 48)
	_fail_no.size = Vector2(80, 28)
	_fail_no.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fail_no.add_theme_font_size_override("font_size", 19)
	_fail_no.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_fail_no.add_theme_constant_override("outline_size", 2)
	_fail_panel.add_child(_fail_no)

	_gameover_image = TextureRect.new()
	_gameover_image.name = "GameOverImage"
	_gameover_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_gameover_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_gameover_image.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_gameover_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gameover_image.size = Vector2(532, 78)
	_gameover_image.position = Vector2((STAGE_W - 532.0) * 0.5, (STAGE_H - 78.0) * 0.5)
	_gameover_image.visible = false
	if ResourceLoader.exists(GAME_OVER_IMAGE):
		_gameover_image.texture = load(GAME_OVER_IMAGE) as Texture2D
	_stage.add_child(_gameover_image)


## Yes is green and No is red; the selected text flashes.
func _update_fail_ui() -> void:
	if _fail_prompt != null:
		_fail_prompt.text = "Continue?  %d" % int(ceil(_fail_time))
	var pulse: float = 0.30 + 0.70 * (0.5 + 0.5 * sin(_fail_flash_t * 10.0))
	var yes_col: Color = Color(1, 1, 1, 0.55)
	var no_col: Color = Color(1, 1, 1, 0.55)
	if _fail_idx == 0:
		yes_col = Color(0.30, 1.0, 0.45, pulse)
	else:
		no_col = Color(1.0, 0.30, 0.26, pulse)
	if _fail_yes != null:
		_fail_yes.add_theme_color_override("font_color", yes_col)
	if _fail_no != null:
		_fail_no.add_theme_color_override("font_color", no_col)


func _layout_stage() -> void:
	if _stage == null:
		return
	var vs: Vector2 = get_viewport_rect().size
	if vs.x <= 0.0 or vs.y <= 0.0:
		return
	var s: float = minf(vs.x / STAGE_W, vs.y / STAGE_H)
	_stage.scale = Vector2(s, s)
	_stage.position = (vs - Vector2(STAGE_W, STAGE_H) * s) * 0.5


func _build_enemy_sprites() -> void:
	for ch in _enemy_layer.get_children():
		ch.queue_free()
	for e in enemies:
		e.node = null
		if e.invisible:
			continue
		var tex: Texture2D = _load_monster(e.battler_name)
		var tr := TextureRect.new()
		tr.texture = tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sz := Vector2(32, 36)
		if tex != null:
			sz = tex.get_size() * 1.7
		tr.size = sz
		tr.position = Vector2(float(e.x) * 2.0, float(e.y) * 1.45 + 24.0)
		tr.pivot_offset = Vector2(sz.x * 0.5, sz.y * 0.5)
		_enemy_layer.add_child(tr)
		e.node = tr
	_enemy_cursor = Label.new()
	_enemy_cursor.text = "▼"
	_enemy_cursor.add_theme_font_size_override("font_size", 16)
	_enemy_cursor.add_theme_color_override("font_color", Color(1.0, 0.95, 0.35))
	_enemy_cursor.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_enemy_cursor.add_theme_constant_override("outline_size", 3)
	_enemy_cursor.visible = false
	_enemy_cursor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_enemy_cursor.z_index = 5
	_enemy_layer.add_child(_enemy_cursor)


## Party sprites on the battlefield (BattleCharSet, actor battle_x / battle_y).
func _build_actor_sprites() -> void:
	if _actor_layer == null:
		return
	for ch in _actor_layer.get_children():
		ch.queue_free()
	for a in party:
		a.sprite = null
		a.anim_sprite = null
		a.idle_frames = []
		a.pose_lock = false
		a.pose_frames = []
		a.pose_is_battle = false
		a.pose_anim_id = 0
		a.pose_cells = []
		a.pose_timings = []
		a.pose_atlas = {}
		a.pose_frame_idx = -1
		a.pose_hold = false
		a.pose_holding = false
		for col in 3:
			var ft: Texture2D = _make_battler_frame(a.battler_name, a.battler_index, col)
			if ft != null:
				a.idle_frames.append(ft)
		var sz := Vector2(48, 48) * 2.0
		var tr := TextureRect.new()
		tr.texture = a.idle_frames[0] if not a.idle_frames.is_empty() else null
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tr.size = sz
		tr.pivot_offset = sz * 0.5
		tr.position = _actor_pos(a) - sz * 0.5
		_actor_layer.add_child(tr)
		a.sprite = tr
		# Battle-animation pose sprite (Mario-Stand, Mario-RightHand, ...):
		# 96x96 cells drawn at 2x, like the BattleCharSet frames.
		var an := TextureRect.new()
		an.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		an.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		an.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		an.mouse_filter = Control.MOUSE_FILTER_IGNORE
		an.size = Vector2(96, 96) * ANIM_CELL_SCALE
		an.pivot_offset = an.size * 0.5
		an.position = _actor_pos(a) - an.size * 0.5
		an.visible = false
		_actor_layer.add_child(an)
		a.anim_sprite = an
		_set_actor_pose(a, 0)


func _actor_pos(a: BattleActor) -> Vector2:
	return Vector2(float(a.battle_x) * 2.0, float(a.battle_y) * 1.35 + 8.0)


## The TextureRect that currently draws the actor (charset sprite or the
## battle-animation pose sprite).
func _actor_visual(a: BattleActor) -> TextureRect:
	if a == null:
		return null
	if a.anim_sprite != null and a.anim_sprite.visible:
		return a.anim_sprite
	return a.sprite


## Start a BattlerAnimationPose that is a battle animation (animation_type 1).
## EasyRPG plays these on the actor itself: Mario-Stand (idle), Mario-RightHand
## (attack), Mario-Fire Cast (skill), Mario-LeftHand (item), ...
func _start_actor_battle_anim(a: BattleActor, pose_idx: int, loop: bool, hold: bool = false) -> bool:
	if a == null or a.anim_sprite == null:
		return false
	var ba: Dictionary = battler_animations_db.get(str(a.battler_animation), {})
	var poses: Array = ba.get("poses", [])
	if pose_idx < 0 or pose_idx >= poses.size():
		return false
	var pose: Dictionary = poses[pose_idx]
	if int(pose.get("animation_type", 0)) != 1:
		return false
	var aid: int = int(pose.get("battle_animation_id", 0))
	var anim: Dictionary = animations_db.get(str(aid), {})
	if anim.is_empty():
		return false
	var sheet: Texture2D = _anim_sheet(anim)
	if sheet == null:
		return false
	var frames: Array = anim.get("frames", [])
	if frames.is_empty():
		return false
	a.pose_is_battle = true
	a.pose_anim_id = aid
	a.pose_loop = loop
	a.pose_hold = hold
	a.pose_holding = false
	a.pose_lock = true
	a.pose_frames = []
	a.pose_anim_t = 0.0
	a.pose_frame_idx = -1
	a.pose_cells = frames
	a.pose_sheet = sheet
	a.pose_cell_px = 128.0 if bool(anim.get("large", false)) else 96.0
	a.pose_anim_pos = int(anim.get("position", 2))
	a.pose_timings = anim.get("timings", [])
	a.pose_timing_idx = 0
	a.pose_atlas = {}
	a.pose_duration = float(frames.size()) * ANIM_FRAME_TIME
	if a.sprite != null:
		a.sprite.visible = false
	a.anim_sprite.visible = true
	a.anim_sprite.modulate = Color(1, 1, 1, 1)
	a.anim_sprite.scale = Vector2(1, 1)
	a.anim_sprite.rotation_degrees = 0.0
	_apply_actor_anim_frame(a, 0)
	return true


func _stop_actor_battle_anim(a: BattleActor) -> void:
	a.pose_is_battle = false
	a.pose_anim_id = 0
	a.pose_hold = false
	a.pose_holding = false
	a.pose_frame_idx = -1
	a.pose_cells = []
	a.pose_timings = []
	a.pose_atlas = {}
	if a.anim_sprite != null:
		for ch in a.anim_sprite.get_children():
			ch.queue_free()
		a.anim_sprite.visible = false
	if a.sprite != null:
		a.sprite.visible = true
		a.sprite.scale = Vector2(1, 1)
		a.sprite.modulate = Color(1, 1, 1, 1)
		a.sprite.rotation_degrees = 0.0
		a.sprite.position = _actor_pos(a) - a.sprite.size * 0.5


## Draw one frame of the actor's battle-animation pose. EasyRPG anchor:
## actor battle position + position offset (0 up, 1 middle, 2 down = +half
## height) + cell x/y, all at 2x stage scale.
func _apply_actor_anim_frame(a: BattleActor, fi: int) -> void:
	if a == null or a.anim_sprite == null:
		return
	var frames: Array = a.pose_cells
	if frames.is_empty():
		return
	var frame_cells: Array = frames[fi % frames.size()]
	var cell_px: float = a.pose_cell_px
	var cell_size: Vector2 = Vector2(cell_px, cell_px) * ANIM_CELL_SCALE
	var base: Vector2 = _actor_pos(a)
	if a.pose_anim_pos == 2:
		base.y += 48.0
	elif a.pose_anim_pos == 0:
		base.y -= 48.0
	var tr: TextureRect = a.anim_sprite
	tr.size = cell_size
	tr.pivot_offset = cell_size * 0.5
	for ch in tr.get_children():
		ch.queue_free()
	if frame_cells.is_empty() or not (frame_cells[0] is Array) or frame_cells[0].size() < 8:
		tr.texture = null
		tr.position = base - cell_size * 0.5
		return
	var c: Array = frame_cells[0]
	tr.texture = _actor_pose_atlas(a, int(c[0]), cell_px)
	var zoom: float = maxf(0.01, float(c[3]) / 100.0)
	var alpha: float = clampf((100.0 - float(c[4])) / 100.0, 0.0, 1.0)
	if zoom != 1.0:
		tr.scale = Vector2(zoom, zoom)
	var tone := Color(float(c[5]) / 100.0, float(c[6]) / 100.0, float(c[7]) / 100.0, alpha)
	if tone != Color(1, 1, 1, 1):
		tr.modulate = tone
	tr.position = base + Vector2(float(c[1]), float(c[2])) * ANIM_CELL_SCALE - cell_size * 0.5
	# Extra cells of the same frame (afterimages, hammer, ...), drawn on top
	# in the same order as the animation data.
	for ci in range(1, frame_cells.size()):
		var ec = frame_cells[ci]
		if not (ec is Array) or ec.size() < 8:
			continue
		var ex := TextureRect.new()
		ex.texture = _actor_pose_atlas(a, int(ec[0]), cell_px)
		ex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ex.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		ex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ex.size = cell_size
		ex.pivot_offset = cell_size * 0.5
		var ez: float = maxf(0.01, float(ec[3]) / 100.0)
		if ez != 1.0:
			ex.scale = Vector2(ez, ez)
		var ea: float = clampf((100.0 - float(ec[4])) / 100.0, 0.0, 1.0)
		var et := Color(float(ec[5]) / 100.0, float(ec[6]) / 100.0, float(ec[7]) / 100.0, ea)
		if et != Color(1, 1, 1, 1):
			ex.modulate = et
		ex.position = Vector2(float(ec[1]) - float(c[1]), float(ec[2]) - float(c[2])) * ANIM_CELL_SCALE
		tr.add_child(ex)


func _actor_pose_atlas(a: BattleActor, cid: int, cell_px: float) -> AtlasTexture:
	var at: AtlasTexture = a.pose_atlas.get(cid)
	if at == null:
		at = AtlasTexture.new()
		at.atlas = a.pose_sheet
		at.region = Rect2(float(cid % 5) * cell_px, float(int(cid / 5)) * cell_px, cell_px, cell_px)
		a.pose_atlas[cid] = at
	return at


## EasyRPG pose order (Sprite_Actor::AnimationState - 1):
## 0 Idle, 1 Right Hand, 2 Left Hand, 3 Skill Use, 4 Dead, 5 Damage,
## 6 Bad Status, 7 Defending, 8 Walking Left, 9 Walking Right, 10 Victory,
## 11 Item, 12+ skill poses (Jump, Fire Ball, Hammer, ...).
func _set_actor_pose(a: BattleActor, pose_idx: int) -> void:
	if a == null or a.sprite == null:
		return
	if pose_idx == 0 and a.defending:
		pose_idx = 7
	if pose_idx == 0:
		a.pose_lock = false
		a.pose_frames = []
		a.pose_anim_t = 0.0
		a.pose_hold = false
		a.pose_holding = false
		if _start_actor_battle_anim(a, 0, true):
			return
		_stop_actor_battle_anim(a)
		if not a.idle_frames.is_empty():
			a.sprite.texture = a.idle_frames[0]
		return
	var ba: Dictionary = battler_animations_db.get(str(a.battler_animation), {})
	var poses: Array = ba.get("poses", [])
	if pose_idx < 0 or pose_idx >= poses.size():
		return
	# Defending, Walking Right (escape) and Victory loop. Dead holds its last
	# frame. Action poses hold until the action animation ends (WaitAfterFinish).
	var loop: bool = pose_idx == 7 or pose_idx == 9 or pose_idx == 10
	var hold: bool = not loop and pose_idx != 5 and pose_idx != 11
	if _start_actor_battle_anim(a, pose_idx, loop, hold):
		return
	_stop_actor_battle_anim(a)
	var pose: Dictionary = poses[pose_idx]
	var bname: String = str(pose.get("battler_name", "")).strip_edges()
	if bname == "":
		# EasyRPG do_not_draw: empty charset pose hides the actor during the action.
		a.sprite.visible = false
		a.pose_lock = true
		a.pose_frames = []
		a.pose_hold = true
		a.pose_holding = true
		return
	var frames: Array = []
	var try_idx: int = pose_idx
	for _attempt in 3:
		if try_idx >= 0 and try_idx < poses.size():
			var p: Dictionary = poses[try_idx]
			var bn: String = str(p.get("battler_name", ""))
			var brow: int = int(p.get("battler_index", 0))
			frames = []
			for col in 3:
				var ft: Texture2D = _make_battler_frame(bn, brow, col)
				if ft != null:
					frames.append(ft)
			if not frames.is_empty():
				break
		# Fallback: other-hand attack pose, then cast pose, then stay idle.
		try_idx = 2 if try_idx == 1 else (3 if try_idx == 2 else 0)
	if frames.is_empty():
		return
	a.pose_frames = frames
	a.pose_anim_t = 0.0
	a.pose_hold = hold
	a.pose_holding = false
	# EasyRPG: attack poses run 40 ticks (0.67 s), other poses 30 ticks (0.5 s).
	a.pose_duration = 40.0 / 60.0 if pose_idx == 1 or pose_idx == 2 else 30.0 / 60.0
	a.sprite.texture = frames[0]
	a.pose_lock = true


## EasyRPG FinishPose: after the action animation ends, the actor returns to
## idle (or to the Defending pose) when the pose animation is done.
func _actor_finish_pose(a: BattleActor) -> void:
	if a == null or a.sprite == null:
		return
	if a.pose_is_battle:
		if a.pose_holding:
			_set_actor_pose(a, 0)
		else:
			a.pose_hold = false
	elif a.pose_lock:
		_set_actor_pose(a, 0)


func _lunge_actor(a: BattleActor) -> void:
	if a == null or a.sprite == null:
		return
	_pulse_face(a)
	_set_actor_pose(a, 1)
	var n: TextureRect = _actor_visual(a)
	if n == null:
		return
	var base: Vector2 = n.position
	var tw := create_tween()
	tw.tween_property(n, "position", base + Vector2(-26, 0), 0.05)
	tw.tween_property(n, "position", base, 0.07)


func _cast_actor(a: BattleActor, pose_idx: int = 3) -> void:
	if a == null or a.sprite == null:
		return
	_pulse_face(a)
	_set_actor_pose(a, pose_idx)
	var n: TextureRect = _actor_visual(a)
	if n == null:
		return
	var tw := create_tween()
	tw.tween_property(n, "scale", Vector2(1.12, 1.12), 0.06)
	tw.tween_property(n, "scale", Vector2(1.0, 1.0), 0.09)


func _build_party_ui() -> void:
	for ch in _party_layer.get_children():
		ch.queue_free()
	_party_slots.clear()
	var n: int = party.size()
	if n <= 0:
		return
	var slot_w: float = (STAGE_W - 24.0 - 10.0 * float(n - 1)) / float(n)
	for i in n:
		var a: BattleActor = party[i]
		var slot := Panel.new()
		slot.position = Vector2(12.0 + float(i) * (slot_w + 10.0), PARTY_Y)
		slot.size = Vector2(slot_w, 90.0)
		var style := _make_box(Color(0.04, 0.06, 0.18, 0.86), Color(0.85, 0.88, 1.0), 2, 4)
		slot.add_theme_stylebox_override("panel", style)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_party_layer.add_child(slot)

		var face := TextureRect.new()
		face.texture = _make_face(a.face_index, a.display_name)
		face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		face.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		face.position = Vector2(6, 8)
		face.size = Vector2(74, 74)
		face.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(face)

		var name_lbl := Label.new()
		name_lbl.position = Vector2(84, 5)
		name_lbl.size = Vector2(slot_w - 90, 18)
		name_lbl.add_theme_font_size_override("font_size", 13)
		name_lbl.add_theme_color_override("font_color", Color(1, 1, 1))
		name_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0))
		name_lbl.add_theme_constant_override("outline_size", 2)
		name_lbl.text = a.display_name
		slot.add_child(name_lbl)

		var hp_tag := Label.new()
		hp_tag.text = "HP"
		hp_tag.position = Vector2(84, 25)
		hp_tag.add_theme_font_size_override("font_size", 11)
		hp_tag.add_theme_color_override("font_color", Color(0.55, 0.95, 0.6))
		slot.add_child(hp_tag)
		var hp_val := Label.new()
		hp_val.position = Vector2(110, 24)
		hp_val.add_theme_font_size_override("font_size", 12)
		hp_val.add_theme_color_override("font_color", Color(1, 1, 1))
		slot.add_child(hp_val)

		var sp_tag := Label.new()
		sp_tag.text = "SP"
		sp_tag.position = Vector2(84, 42)
		sp_tag.add_theme_font_size_override("font_size", 11)
		sp_tag.add_theme_color_override("font_color", Color(0.55, 0.8, 1.0))
		slot.add_child(sp_tag)
		var sp_val := Label.new()
		sp_val.position = Vector2(110, 41)
		sp_val.add_theme_font_size_override("font_size", 12)
		sp_val.add_theme_color_override("font_color", Color(1, 1, 1))
		slot.add_child(sp_val)

		var gauge_bg := ColorRect.new()
		gauge_bg.position = Vector2(84, 64)
		gauge_bg.size = Vector2(slot_w - 94.0, 8)
		gauge_bg.color = Color(0.10, 0.13, 0.32, 0.95)
		gauge_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(gauge_bg)
		var gauge_fill := ColorRect.new()
		gauge_fill.position = Vector2(84, 64)
		gauge_fill.size = Vector2(0, 8)
		gauge_fill.color = Color(0.35, 0.85, 1.0)
		gauge_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(gauge_fill)

		_party_slots.append({
			"panel": slot, "style": style, "face": face,
			"hp": hp_val, "sp": sp_val,
			"gauge": gauge_fill, "gauge_bg": gauge_bg,
		})


func _refresh_party_ui() -> void:
	for i in mini(party.size(), _party_slots.size()):
		var s: Dictionary = _party_slots[i]
		var a: BattleActor = party[i]
		var hp_val: Label = s["hp"]
		var sp_val: Label = s["sp"]
		hp_val.text = "%d/%d" % [a.hp, a.max_hp]
		sp_val.text = "%d/%d" % [a.sp, a.max_sp]
		var fill: ColorRect = s["gauge"]
		var bg: ColorRect = s["gauge_bg"]
		var ratio: float = clampf(a.atb / ATB_MAX, 0.0, 1.0)
		fill.size.x = bg.size.x * ratio
		fill.color = Color(1.0, 0.95, 0.35) if ratio >= 1.0 else Color(0.35, 0.85, 1.0)
		var st: StyleBoxFlat = s["style"]
		if state == State.MENU and _ally_cursor_idx == i:
			st.border_color = Color(1.0, 0.95, 0.4)
		else:
			st.border_color = Color(0.85, 0.88, 1.0)
		var face: TextureRect = s["face"]
		face.modulate = Color(1, 1, 1, 1) if a.alive else Color(0.35, 0.35, 0.42, 0.7)


# ---------------------------------------------------------------------------
# Message box
# ---------------------------------------------------------------------------

func _show_text(text: String) -> void:
	_msg_label.text = text
	var lines: int = 0
	for part in text.split("\n"):
		lines += maxi(1, int(ceil(float(part.length()) * 7.2 / 596.0)))
	var h: float = 16.0 + float(lines) * 18.0
	_msg_panel.size = Vector2(620.0, h)
	_msg_label.size = Vector2(596.0, h)
	_msg_panel.visible = text != ""
	_reposition_msg()


## Keep battle messages clear of the top command bar.
func _reposition_msg() -> void:
	if _msg_panel == null:
		return
	if _menu_panel != null and _menu_panel.visible:
		_msg_panel.position = Vector2(10.0, _menu_panel.position.y + _menu_panel.size.y + 4.0)
	else:
		_msg_panel.position = Vector2(10.0, 6.0)


func _clear_msg() -> void:
	_msg_label.text = ""
	_msg_panel.visible = false
	_msg_wait = 0.0


func _say(text: String, hold: float = 0.75) -> void:
	_show_text(text)
	_msg_wait = hold + minf(2.4, float(text.length()) * 0.012)
	while _msg_wait > 0.0 and is_inside_tree():
		await get_tree().process_frame


func _sleep(t: float) -> void:
	if t > 0.0:
		await get_tree().create_timer(t).timeout


# ---------------------------------------------------------------------------
# Menus
# ---------------------------------------------------------------------------

func _open_commands(actor: BattleActor) -> void:
	_active_actor = actor
	_ctx = {"actor": actor, "cmd_id": -1, "skill_id": -1, "item_id": -1}
	_pending_ctx = {}
	_menu_mode = "cmd"
	_menu_items.clear()
	for cid in actor.commands:
		var c: Dictionary = commands_db.get(str(int(cid)), {})
		if c.is_empty():
			continue
		_menu_items.append({"id": int(cid), "label": str(c.get("name", ""))})
	if _menu_items.is_empty():
		_menu_items = [
			{"id": 7, "label": "Attack"},
			{"id": 3, "label": "Defend"},
		]
	_menu_idx = 0
	state = State.MENU
	_clear_msg()
	_render_menu()
	_update_target_cursor()


func _open_skill_list(actor: BattleActor) -> void:
	_active_actor = actor
	var items: Array = []
	for sid in actor.skill_ids:
		var sk: Dictionary = skills_db.get(str(int(sid)), {})
		if sk.is_empty():
			continue
		if str(sk.get("name", "")).begins_with("---"):
			continue
		items.append({"id": int(sid), "label": str(sk.get("name", "Skill"))})
	if items.is_empty():
		SFX.play_buzzer()
		_show_text("No Specials learned yet!")
		state = State.MENU
		_menu_mode = "cmd"
		_render_menu()
		return
	_menu_mode = "skill"
	_menu_items = items
	_menu_idx = 0
	state = State.MENU
	_render_menu()
	_update_target_cursor()


func _item_usable(it: Dictionary) -> bool:
	var typ: int = int(it.get("type", 0))
	if typ == 6:
		return true
	if typ == 9 and int(it.get("skill_id", 0)) > 0:
		return true
	return false


func _open_item_list(actor: BattleActor) -> void:
	_active_actor = actor
	var items: Array = []
	var keys: Array = PORT_EVENTS.items.keys()
	keys.sort_custom(func(a, b): return str(a).to_int() < str(b).to_int())
	for k in keys:
		var cnt: int = int(PORT_EVENTS.items[k])
		if cnt <= 0:
			continue
		var it: Dictionary = items_db.get(str(int(k)), {})
		if it.is_empty() or not _item_usable(it):
			continue
		items.append({"id": int(k), "label": "%s x%d" % [str(it.get("name", "Item")), cnt]})
	if items.is_empty():
		SFX.play_buzzer()
		_show_text("No items!")
		_menu_mode = "cmd"
		state = State.MENU
		_render_menu()
		return
	_menu_mode = "item"
	_menu_items = items
	_menu_idx = 0
	state = State.MENU
	_render_menu()
	_update_target_cursor()


## RPG Maker XP style command window: a horizontal bar along the top of the
## screen for the actor commands, and a vertical window for lists and targets.
func _render_menu() -> void:
	if _menu_mode == "" or _menu_items.is_empty():
		_menu_panel.visible = false
		_reposition_msg()
		return
	var rows: Array = []
	for i in _menu_items.size():
		rows.append({"label": str(_menu_items[i].get("label", "")), "selected": i == _menu_idx})
	var title: String = ""
	match _menu_mode:
		"skill":
			title = "Specials"
		"item":
			title = "Item"
		"target_enemy", "target_ally":
			title = "Choose a target"
	var horizontal: bool = _menu_mode == "cmd"
	_menu_panel.horizontal = horizontal
	_menu_panel.title = title
	_menu_panel.rows = rows
	if horizontal:
		_menu_panel.font_size = 15
		_menu_panel.position = Vector2(8.0, 6.0)
		_menu_panel.size = Vector2(STAGE_W - 16.0, 44.0)
	else:
		_menu_panel.font_size = 14
		var font: Font = _menu_panel.get_theme_default_font()
		var w: float = 180.0
		for r in rows:
			w = maxf(w, font.get_string_size(str(r["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 48.0)
		if title != "":
			w = maxf(w, font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 40.0)
		var h: float = 12.0 + (20.0 if title != "" else 0.0) + float(rows.size()) * 26.0
		_menu_panel.position = Vector2(8.0, 6.0)
		_menu_panel.size = Vector2(minf(w, 320.0), h)
	_menu_panel.visible = true
	_menu_panel.queue_redraw()
	_reposition_msg()


func _update_target_cursor() -> void:
	_ally_cursor_idx = -1
	if _enemy_cursor == null:
		return
	_enemy_cursor.visible = false
	if _menu_idx < 0 or _menu_idx >= _menu_items.size():
		return
	if _menu_mode == "target_enemy":
		var idx: int = int(_menu_items[_menu_idx].get("id", -1))
		if idx >= 0 and idx < enemies.size():
			var n: TextureRect = enemies[idx].node
			if n != null and n.visible:
				_enemy_cursor.position = n.position + Vector2(n.size.x * 0.5 - 6.0, -20.0)
				_enemy_cursor.visible = true
	elif _menu_mode == "target_ally":
		_ally_cursor_idx = int(_menu_items[_menu_idx].get("id", -1))


func _open_target_enemy(ctx: Dictionary) -> void:
	var ids: Array[int] = []
	for i in enemies.size():
		if enemies[i].alive:
			ids.append(i)
	if ids.is_empty():
		_open_commands(_active_actor)
		return
	if ids.size() == 1:
		ctx["target"] = enemies[ids[0]]
		_start_party_action(ctx)
		return
	_pending_ctx = ctx
	_menu_mode = "target_enemy"
	_menu_items = []
	for i in ids:
		_menu_items.append({"id": i, "label": enemies[i].display_name})
	_menu_idx = 0
	state = State.MENU
	_clear_msg()
	_render_menu()
	_update_target_cursor()


func _open_target_ally(ctx: Dictionary) -> void:
	var ids: Array[int] = []
	for i in party.size():
		if party[i].alive:
			ids.append(i)
	if ids.is_empty():
		_open_commands(_active_actor)
		return
	if ids.size() == 1:
		ctx["target"] = party[ids[0]]
		_start_party_action(ctx)
		return
	_pending_ctx = ctx
	_menu_mode = "target_ally"
	_menu_items = []
	for i in ids:
		_menu_items.append({"id": i, "label": party[i].display_name})
	_menu_idx = 0
	state = State.MENU
	_clear_msg()
	_render_menu()
	_update_target_cursor()


func _move_menu(dir: int) -> void:
	if _menu_items.is_empty():
		return
	_menu_idx = wrapi(_menu_idx + dir, 0, _menu_items.size())
	_render_menu()
	_update_target_cursor()


func _choose_command(cmd_id: int) -> void:
	var actor: BattleActor = _active_actor
	if actor == null:
		return
	var cmd: Dictionary = commands_db.get(str(cmd_id), {})
	var typ: int = int(cmd.get("type", 0))
	_ctx["cmd_id"] = cmd_id
	match typ:
		0:
			SFX.play_ok()
			_open_target_enemy({"actor": actor, "kind": "attack", "cmd_id": cmd_id})
		3:
			SFX.play_ok()
			_start_party_action({"actor": actor, "kind": "defend", "cmd_id": cmd_id})
		4:
			SFX.play_ok()
			_open_item_list(actor)
		5:
			if not _escape_allowed:
				SFX.play_buzzer()
				_show_text("Can't escape from this battle!")
			else:
				SFX.play_ok()
				_start_party_action({"actor": actor, "kind": "escape", "cmd_id": cmd_id})
		_:
			SFX.play_ok()
			_open_skill_list(actor)


func _choose_skill(sid: int) -> void:
	var actor: BattleActor = _active_actor
	if actor == null:
		return
	var sk: Dictionary = skills_db.get(str(sid), {})
	if sk.is_empty():
		return
	var cost: int = _skill_cost(actor, sk)
	if cost > actor.sp:
		SFX.play_buzzer()
		_show_text("Not enough SP!")
		return
	SFX.play_ok()
	_ctx["skill_id"] = sid
	var scope: int = int(sk.get("scope", 0))
	if _skill_targets_enemies(sk):
		if scope == 1:
			_start_party_action({"actor": actor, "kind": "skill", "cmd_id": int(_ctx.get("cmd_id", 2)), "skill_id": sid, "all": true})
		else:
			_open_target_enemy({"actor": actor, "kind": "skill", "cmd_id": int(_ctx.get("cmd_id", 2)), "skill_id": sid})
	else:
		if scope == 4 or scope == 3:
			_start_party_action({"actor": actor, "kind": "skill", "cmd_id": int(_ctx.get("cmd_id", 2)), "skill_id": sid, "all": true})
		else:
			_open_target_ally({"actor": actor, "kind": "skill", "cmd_id": int(_ctx.get("cmd_id", 2)), "skill_id": sid})


func _choose_item(item_id: int) -> void:
	var actor: BattleActor = _active_actor
	if actor == null:
		return
	var it: Dictionary = items_db.get(str(item_id), {})
	if it.is_empty():
		return
	SFX.play_ok()
	_ctx["item_id"] = item_id
	var ctx := {"actor": actor, "kind": "item", "cmd_id": int(_ctx.get("cmd_id", 4)), "item_id": item_id}
	if int(it.get("type", 0)) == 6:
		_open_target_ally(ctx)
	else:
		_open_target_enemy(ctx)


func _menu_confirm() -> void:
	if _menu_idx < 0 or _menu_idx >= _menu_items.size():
		return
	var id: int = int(_menu_items[_menu_idx].get("id", 0))
	match _menu_mode:
		"cmd":
			_choose_command(id)
		"skill":
			_choose_skill(id)
		"item":
			_choose_item(id)
		"target_enemy":
			if id >= 0 and id < enemies.size():
				var c: Dictionary = _pending_ctx.duplicate()
				c["target"] = enemies[id]
				_start_party_action(c)
		"target_ally":
			if id >= 0 and id < party.size():
				var c2: Dictionary = _pending_ctx.duplicate()
				c2["target"] = party[id]
				_start_party_action(c2)


func _menu_cancel() -> void:
	match _menu_mode:
		"cmd":
			SFX.play_buzzer()
		"skill", "item":
			SFX.play_cancel()
			_open_commands(_active_actor)
		"target_enemy", "target_ally":
			SFX.play_cancel()
			var kind: String = str(_pending_ctx.get("kind", "attack"))
			_pending_ctx = {}
			if kind == "skill":
				_open_skill_list(_active_actor)
			elif kind == "item":
				_open_item_list(_active_actor)
			else:
				_open_commands(_active_actor)


func _unhandled_input(event: InputEvent) -> void:
	if _fail_active:
		if event.is_action_pressed("move_left") or event.is_action_pressed("move_up"):
			if _fail_idx != 0:
				_fail_idx = 0
				SFX.play_cursor()
				_update_fail_ui()
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("move_right") or event.is_action_pressed("move_down"):
			if _fail_idx != 1:
				_fail_idx = 1
				SFX.play_cursor()
				_update_fail_ui()
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("confirm") or event.is_action_pressed("ui_accept"):
			_fail_choice = _fail_idx
			_fail_active = false
			SFX.play_ok()
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("cancel") or event.is_action_pressed("ui_cancel"):
			_fail_choice = 1
			_fail_active = false
			SFX.play_cancel()
			get_viewport().set_input_as_handled()
			return
		get_viewport().set_input_as_handled()
		return
	if _msg_wait > 0.0 and (event.is_action_pressed("confirm") or event.is_action_pressed("cancel")):
		_msg_wait = 0.0
		get_viewport().set_input_as_handled()
		return
	if state != State.MENU or _menu_items.is_empty():
		return
	if event.is_action_pressed("move_up"):
		_move_menu(-1)
		SFX.play_cursor()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("move_down"):
		_move_menu(1)
		SFX.play_cursor()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("confirm"):
		SFX.play_ok()
		_menu_confirm()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("cancel"):
		_menu_cancel()
		get_viewport().set_input_as_handled()


func _start_party_action(action: Dictionary) -> void:
	_ctx = {}
	_pending_ctx = {}
	_menu_mode = ""
	_menu_panel.visible = false
	_enemy_cursor.visible = false
	_ally_cursor_idx = -1
	_clear_msg()
	_run_party_action(action)


# ---------------------------------------------------------------------------
# Battle start / main loop
# ---------------------------------------------------------------------------

func _begin_battle() -> void:
	_battle_over = false
	_turn = 0
	_pages_done.clear()
	_black_fade.visible = true
	_black_fade.modulate.a = 1.0
	SFX.play_battle_start()
	var tw := create_tween()
	tw.tween_property(_black_fade, "modulate:a", 0.0, 0.5)
	await _sleep(0.45)
	if _is_port and not _troop_pages.is_empty():
		await _run_pages(null, null, -1)
	_black_fade.visible = false
	if not _battle_over:
		_clear_msg()
		state = State.ATB


func _process(delta: float) -> void:
	if _fail_active:
		_fail_flash_t += delta
		_update_fail_ui()
	if _msg_wait > 0.0:
		_msg_wait = maxf(0.0, _msg_wait - delta)
	# Idle frames 0,1,2,1,0 like EasyRPG / RPG Maker 2003, a little faster (0.12 s each).
	_actor_anim_t += delta
	const ACTOR_IDLE_SEQ := [0, 1, 2, 1, 0]
	var anim_col: int = ACTOR_IDLE_SEQ[int(_actor_anim_t / 0.12) % 5]
	for a in party:
		if a.sprite == null or not a.alive:
			continue
		if a.pose_is_battle:
			# Battle-animation pose: 2 ticks (2/60 s) per frame, like EasyRPG.
			a.pose_anim_t += delta
			var nframes: int = a.pose_cells.size()
			if nframes <= 0:
				continue
			var fi: int = int(a.pose_anim_t / ANIM_FRAME_TIME)
			if fi >= nframes:
				if a.pose_loop:
					fi = fi % nframes
				elif a.pose_hold:
					fi = nframes - 1
					a.pose_holding = true
				else:
					_set_actor_pose(a, 0)
					continue
			if fi != a.pose_frame_idx:
				a.pose_frame_idx = fi
				_apply_actor_anim_frame(a, fi)
				while a.pose_timing_idx < a.pose_timings.size() and int(a.pose_timings[a.pose_timing_idx][0]) <= fi + 1:
					_anim_timing(a.pose_timings[a.pose_timing_idx], [{"pos": _actor_pos(a), "t": a}])
					a.pose_timing_idx += 1
			continue
		if a.pose_lock:
			if a.pose_frames.is_empty():
				continue
			a.pose_anim_t += delta
			if a.pose_anim_t >= a.pose_duration:
				if a.pose_hold:
					a.pose_holding = true
					a.pose_anim_t = a.pose_duration
				else:
					_set_actor_pose(a, 0)
					continue
			var pcol: int = ACTOR_IDLE_SEQ[int(minf(a.pose_anim_t, a.pose_duration - 0.001) / 0.1667) % 5]
			a.sprite.texture = a.pose_frames[pcol % a.pose_frames.size()]
		elif not a.idle_frames.is_empty():
			a.sprite.texture = a.idle_frames[anim_col % a.idle_frames.size()]
	if state == State.ATB and not _battle_over and not _busy:
		var ready_actor: BattleActor = null
		var ready_enemy: BattleEnemy = null
		var best: float = -1.0
		for a in party:
			if not a.alive:
				continue
			a.atb = minf(ATB_MAX, a.atb + ATB_MAX * float(a.agi + 3) / 60.0 * delta)
			if a.atb >= ATB_MAX and a.atb > best:
				best = a.atb
				ready_actor = a
		for e in enemies:
			if not e.alive:
				continue
			e.atb = minf(ATB_MAX, e.atb + ATB_MAX * float(e.agi + 3) / 60.0 * delta)
			if e.atb >= ATB_MAX and e.atb > best:
				best = e.atb
				ready_enemy = e
				ready_actor = null
		if ready_actor != null:
			_open_commands(ready_actor)
		elif ready_enemy != null:
			_run_enemy_turn(ready_enemy)
	_refresh_party_ui()


func _run_party_action(action: Dictionary) -> void:
	_busy = true
	state = State.BUSY
	_menu_panel.visible = false
	_enemy_cursor.visible = false
	_ally_cursor_idx = -1
	_clear_msg()
	var actor: BattleActor = action.get("actor") as BattleActor
	if actor == null:
		_busy = false
		state = State.ATB
		return
	actor.atb = 0.0
	actor.defending = false
	if actor.alive:
		_set_actor_pose(actor, 0)
	actor.last_action = int(action.get("cmd_id", -1))
	if _is_port and not _troop_pages.is_empty():
		await _run_pages(actor, null, actor.last_action)
	if not _battle_over and actor.alive:
		await _perform_party(actor, action)
	if not _battle_over:
		actor.turn_count += 1
		var res: String = _check_end()
		if res != "":
			_busy = false
			_finish(res)
			return
	_busy = false
	if not _battle_over:
		_clear_msg()
		state = State.ATB


func _run_enemy_turn(enemy: BattleEnemy) -> void:
	_busy = true
	state = State.BUSY
	_clear_msg()
	enemy.atb = 0.0
	enemy.defending = false
	if _is_port and not _troop_pages.is_empty():
		await _run_pages(null, enemy, -1)
	if not _battle_over and enemy.alive:
		var act: Dictionary = _choose_enemy_action(enemy)
		await _perform_enemy(enemy, act)
	if not _battle_over:
		enemy.turn_count += 1
		var res: String = _check_end()
		if res != "":
			_busy = false
			_finish(res)
			return
	_busy = false
	if not _battle_over:
		_clear_msg()
		state = State.ATB


func _check_end() -> String:
	var any_enemy: bool = false
	for e in enemies:
		if e.alive:
			any_enemy = true
			break
	if not any_enemy:
		return "win"
	for a in party:
		if a.alive:
			return ""
	return "lose"


# ---------------------------------------------------------------------------
# Troop event pages (tutorial messages, intros, rewards)
# ---------------------------------------------------------------------------

func _check_turns(turn: int, begin: int, interval: int) -> bool:
	if interval <= 0:
		return turn == begin
	if turn < begin:
		return false
	return (turn - begin) % interval == 0


func _find_actor(aid: int) -> BattleActor:
	for a in party:
		if a.id == aid:
			return a
	return null


func _page_cond_ok(cond: Dictionary, src_actor: BattleActor, src_enemy: BattleEnemy, action_id: int) -> bool:
	var flags: Array = cond.get("flags", [])
	if flags.is_empty():
		return false
	var has_actor: bool = flags.has("turn_actor")
	var has_cmd: bool = flags.has("command_actor")
	var has_enemy: bool = flags.has("turn_enemy")
	if has_actor or has_cmd:
		if src_actor == null:
			return false
		if has_actor:
			var taid: int = int(cond.get("turn_actor_id", 0))
			if taid > 0 and src_actor.id != taid:
				return false
			if not _check_turns(src_actor.turn_count, int(cond.get("turn_actor_b", 0)), int(cond.get("turn_actor_a", 0))):
				return false
		if has_cmd:
			var caid: int = int(cond.get("cmd_actor", 0))
			if caid > 0 and src_actor.id != caid:
				return false
			if action_id != int(cond.get("cmd_id", 0)):
				return false
	if has_enemy:
		if src_enemy == null:
			return false
		var teid: int = int(cond.get("turn_enemy_id", 0))
		if teid > 0 and src_enemy.index + 1 != teid:
			return false
		if not _check_turns(src_enemy.turn_count, int(cond.get("turn_enemy_b", 0)), int(cond.get("turn_enemy_a", 0))):
			return false
	if flags.has("turn"):
		if not _check_turns(_turn, int(cond.get("turn_b", 0)), int(cond.get("turn_a", 0))):
			return false
	if flags.has("switch_a") and not bool(PORT_EVENTS.switches.get(int(cond.get("sw_a", 0)), false)):
		return false
	if flags.has("switch_b") and not bool(PORT_EVENTS.switches.get(int(cond.get("sw_b", 0)), false)):
		return false
	if flags.has("variable"):
		if int(PORT_EVENTS.vars.get(int(cond.get("var", 0)), 0)) < int(cond.get("var_val", 0)):
			return false
	if flags.has("enemy_hp"):
		var ei: int = int(cond.get("enemy_id", 1)) - 1
		if ei < 0 or ei >= enemies.size():
			return false
		var pct: int = 100 * enemies[ei].hp / maxi(1, enemies[ei].max_hp)
		if pct < int(cond.get("enemy_hp_min", 0)) or pct > int(cond.get("enemy_hp_max", 100)):
			return false
	if flags.has("actor_hp"):
		var act: BattleActor = _find_actor(int(cond.get("actor_id", 1)))
		if act == null:
			return false
		var pct2: int = 100 * act.hp / maxi(1, act.max_hp)
		if pct2 < int(cond.get("actor_hp_min", 0)) or pct2 > int(cond.get("actor_hp_max", 100)):
			return false
	return true


func _run_pages(src_actor: BattleActor, src_enemy: BattleEnemy, action_id: int) -> void:
	if _troop_pages.is_empty():
		return
	var guard: int = 0
	while guard < 24:
		guard += 1
		var found: int = -1
		for i in _troop_pages.size():
			if _pages_done.has(i):
				continue
			var pg: Dictionary = _troop_pages[i]
			if _page_cond_ok(pg.get("cond", {}), src_actor, src_enemy, action_id):
				found = i
				break
		if found < 0:
			break
		_pages_done[found] = true
		await _exec_ops(_troop_pages[found].get("ops", []))


func _exec_ops(ops: Array) -> void:
	for op in ops:
		if not (op is Dictionary):
			continue
		var d: Dictionary = op
		match str(d.get("op", "")):
			"msg":
				await _say(_subst(str(d.get("text", ""))))
			"sw":
				_apply_switch(d)
			"var":
				_apply_var(d)
			"gold":
				_apply_gold(d)
			"item":
				_apply_item(d)
			"wait":
				var wt: float = clampf(float(d.get("t", 0.0)), 0.0, 2.0)
				if wt > 0.0:
					await _sleep(wt)
			"anim":
				await _play_anim(d)
			"if":
				var c: Array = d.get("c", [])
				if _eval_battle_branch(c):
					await _exec_ops(d.get("then", []))
				else:
					await _exec_ops(d.get("else", []))


func _subst(text: String) -> String:
	var out: String = ""
	var rest: String = text
	while true:
		var i: int = rest.find("{v:")
		if i < 0:
			out += rest
			break
		out += rest.substr(0, i)
		var j: int = rest.find("}", i)
		if j < 0:
			out += rest.substr(i)
			break
		var id: int = int(rest.substr(i + 3, j - i - 3))
		out += str(int(PORT_EVENTS.vars.get(id, 0)))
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


func _eval_battle_branch(c: Array) -> bool:
	if c.size() < 2:
		return false
	match int(c[0]):
		0:
			var want: bool = int(c[2]) == 0 if c.size() > 2 else true
			return bool(PORT_EVENTS.switches.get(int(c[1]), false)) == want
		1:
			var v1: int = int(PORT_EVENTS.vars.get(int(c[1]), 0))
			var v2: int = int(c[3]) if int(c[2]) == 0 else int(PORT_EVENTS.vars.get(int(c[3]), 0))
			return _cmp(v1, v2, int(c[4]))
		2:
			var act: BattleActor = _find_actor(int(c[1]))
			return act != null and act.alive
		3:
			var i: int = int(c[1])
			return i >= 1 and i <= enemies.size() and enemies[i - 1].alive
		5:
			var act5: BattleActor = _find_actor(int(c[1]))
			return act5 != null and act5.last_action == int(c[2])
	return false


func _apply_switch(ins: Dictionary) -> void:
	var a: int = int(ins.get("a", 0))
	var b: int = int(ins.get("b", a))
	var m: int = int(ins.get("m", 0))
	for sid in range(a, b + 1):
		match m:
			0: PORT_EVENTS.switches[sid] = true
			1: PORT_EVENTS.switches[sid] = false
			2: PORT_EVENTS.switches[sid] = not bool(PORT_EVENTS.switches.get(sid, false))


func _apply_var(ins: Dictionary) -> void:
	var a: int = int(ins.get("a", 0))
	var b: int = int(ins.get("b", a))
	var t: int = int(ins.get("t", 0))
	var m: int = int(ins.get("m", 0))
	var val: int = 0
	if t == 0:
		val = int(ins.get("v", 0))
	elif t == 1:
		val = int(PORT_EVENTS.vars.get(int(ins.get("v", 0)), 0))
	elif t == 3:
		val = randi_range(int(ins.get("v", 0)), int(ins.get("v2", ins.get("v", 0))))
	elif t == 8:
		# Enemy stat operand (enemy index, stat: 0 hp 1 sp 2 maxhp 3 maxsp 4 atk ...).
		var eidx: int = int(ins.get("v", 0))
		var stat: int = int(ins.get("v2", 0))
		var en: BattleEnemy = null
		if eidx >= 0 and eidx < enemies.size():
			en = enemies[eidx]
		elif eidx - 1 >= 0 and eidx - 1 < enemies.size():
			en = enemies[eidx - 1]
		if en != null:
			match stat:
				0: val = en.hp
				1: val = en.sp
				2: val = en.max_hp
				3: val = en.max_sp
				4: val = en.atk
				5: val = en.dfn
				6: val = en.spi
				7: val = en.agi
	for vid in range(a, b + 1):
		var cur: int = int(PORT_EVENTS.vars.get(vid, 0))
		match m:
			0: cur = val
			1: cur += val
			2: cur -= val
			3: cur *= val
			4:
				if val != 0:
					cur = int(cur / val)
			5:
				if val != 0:
					cur = cur % val
		PORT_EVENTS.vars[vid] = cur


func _apply_gold(ins: Dictionary) -> void:
	var amount: int = int(ins.get("v", 0))
	if int(ins.get("t", 0)) == 1:
		amount = int(PORT_EVENTS.vars.get(amount, 0))
	if int(ins.get("m", 0)) == 0:
		PORT_EVENTS.gold += amount
	else:
		PORT_EVENTS.gold = maxi(0, PORT_EVENTS.gold - amount)


func _apply_item(ins: Dictionary) -> void:
	var iid: String = str(int(ins.get("id", 0)))
	var n: int = maxi(1, int(ins.get("n", 1)))
	if int(ins.get("m", 0)) == 0:
		PORT_EVENTS.items[iid] = int(PORT_EVENTS.items.get(iid, 0)) + n
	else:
		var left: int = maxi(0, int(PORT_EVENTS.items.get(iid, 0)) - n)
		if left <= 0:
			PORT_EVENTS.items.erase(iid)
		else:
			PORT_EVENTS.items[iid] = left


# ---------------------------------------------------------------------------
# Visual effects
# ---------------------------------------------------------------------------

func _slot_of(actor: BattleActor) -> Dictionary:
	for i in mini(party.size(), _party_slots.size()):
		if party[i] == actor:
			return _party_slots[i]
	return {}


func _pulse_face(actor: BattleActor) -> void:
	var s: Dictionary = _slot_of(actor)
	if s.is_empty():
		return
	var face: TextureRect = s["face"]
	face.pivot_offset = face.size * 0.5
	var tw := create_tween()
	tw.tween_property(face, "scale", Vector2(1.12, 1.12), 0.06)
	tw.tween_property(face, "scale", Vector2(1.0, 1.0), 0.09)


func _flash_actor(actor: BattleActor) -> void:
	_pulse_face(actor)


func _hit_actor_slot(actor: BattleActor) -> void:
	var s: Dictionary = _slot_of(actor)
	if not s.is_empty():
		var panel: Panel = s["panel"]
		var tw := create_tween()
		tw.tween_property(panel, "modulate", Color(1.0, 0.45, 0.45), 0.07)
		tw.tween_property(panel, "modulate", Color(1, 1, 1), 0.2)
	var vis: TextureRect = _actor_visual(actor)
	if vis != null:
		var sw := create_tween()
		sw.tween_property(vis, "modulate", Color(1.0, 0.35, 0.35), 0.07)
		sw.tween_property(vis, "modulate", Color(1, 1, 1), 0.22)
	# EasyRPG: a hit ally plays the Damage pose, then returns to idle/defend.
	if actor.alive:
		_set_actor_pose(actor, 5)


func _hit_enemy(enemy: BattleEnemy) -> void:
	if enemy.node == null:
		return
	var tw := create_tween()
	tw.tween_property(enemy.node, "modulate", Color(1.0, 0.35, 0.35), 0.07)
	tw.tween_property(enemy.node, "modulate", Color(1, 1, 1), 0.22)


func _lunge_enemy(enemy: BattleEnemy) -> void:
	if enemy.node == null:
		return
	var n := enemy.node
	var base: Vector2 = n.position
	var tw := create_tween()
	tw.tween_property(n, "position", base + Vector2(-14, 0), 0.06)
	tw.tween_property(n, "position", base, 0.09)


# ---------------------------------------------------------------------------
# Battle animations (RPG Maker 2000/2003 Animation data, EasyRPG rules)
# ---------------------------------------------------------------------------

const ANIM_FRAME_TIME: float = 2.0 / 60.0
const ANIM_CELL_SCALE: float = 2.0

func _anim_sheet(anim: Dictionary) -> Texture2D:
	var key: String = str(anim.get("image", "")).to_lower()
	if key == "":
		return null
	if _anim_tex_cache.has(key):
		return _anim_tex_cache[key] as Texture2D
	var p: String = BATTLE_DIR + "anim/" + key + ".png"
	var tex: Texture2D = null
	if ResourceLoader.exists(p):
		tex = load(p) as Texture2D
	_anim_tex_cache[key] = tex
	return tex


## Stage position (sprite center) and pixel height of a battler.
func _anim_anchor(t) -> Dictionary:
	if t is BattleActor:
		var a := t as BattleActor
		return {"pos": _actor_pos(a), "height": 96.0}
	if t is BattleEnemy:
		var e := t as BattleEnemy
		if e.node != null:
			return {"pos": e.node.position + e.node.size * 0.5, "height": e.node.size.y}
		return {"pos": Vector2(float(e.x) * 2.0, float(e.y) * 1.45 + 24.0), "height": 64.0}
	return {}


## Play a battle animation on one or more battlers. Returns true when the
## animation data and sheet exist and it played.
func _play_battle_anim(anim_id: int, targets: Array, opts: Dictionary = {}) -> bool:
	if anim_id <= 0 or targets.is_empty() or _anim_layer == null:
		return false
	var anim: Dictionary = animations_db.get(str(anim_id), {})
	if anim.is_empty():
		return false
	var sheet: Texture2D = _anim_sheet(anim)
	if sheet == null:
		return false
	var frames: Array = anim.get("frames", [])
	if frames.is_empty():
		return false
	var large: bool = bool(anim.get("large", false))
	var cell_px: float = 128.0 if large else 96.0
	var cell_size: Vector2 = Vector2(cell_px, cell_px) * ANIM_CELL_SCALE
	# Position: 0 = upper (-half), 1 = middle, 2 = lower (+half).
	var pos_mode: int = int(anim.get("position", 1))
	var anchors: Array = []
	for t in targets:
		if t == null:
			continue
		var info: Dictionary = _anim_anchor(t)
		if info.is_empty():
			continue
		var off: float = 0.0
		if pos_mode == 2:
			off = float(info["height"]) * 0.5
		elif pos_mode == 0:
			off = -float(info["height"]) * 0.5
		anchors.append({"pos": (info["pos"] as Vector2) + Vector2(0.0, off), "t": t})
	if anchors.is_empty():
		return false
	var only_sound: bool = bool(opts.get("only_sound", false))
	var timings: Array = anim.get("timings", [])
	var t_idx: int = 0
	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.size = Vector2(STAGE_W, STAGE_H)
	_anim_layer.add_child(root)
	for fi in frames.size():
		var frame_cells: Array = frames[fi]
		var nodes: Array = []
		if not only_sound:
			for c in frame_cells:
				if not (c is Array) or c.size() < 8:
					continue
				var cid: int = int(c[0])
				var cx: float = float(c[1]) * ANIM_CELL_SCALE
				var cy: float = float(c[2]) * ANIM_CELL_SCALE
				var zoom: float = maxf(0.01, float(c[3]) / 100.0)
				var alpha: float = clampf((100.0 - float(c[4])) / 100.0, 0.0, 1.0)
				var tone := Color(float(c[5]) / 100.0, float(c[6]) / 100.0, float(c[7]) / 100.0, alpha)
				var at := AtlasTexture.new()
				at.atlas = sheet
				at.region = Rect2(float(cid % 5) * cell_px, float(int(cid / 5)) * cell_px, cell_px, cell_px)
				for an in anchors:
					var tr := TextureRect.new()
					tr.texture = at
					tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
					tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
					tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
					tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
					tr.size = cell_size
					tr.pivot_offset = cell_size * 0.5
					tr.scale = Vector2(zoom, zoom)
					tr.modulate = tone
					tr.position = (an["pos"] as Vector2) + Vector2(cx, cy) - cell_size * 0.5
					root.add_child(tr)
					nodes.append(tr)
		while t_idx < timings.size() and int(timings[t_idx][0]) <= fi + 1:
			_anim_timing(timings[t_idx], anchors)
			t_idx += 1
		await _sleep(ANIM_FRAME_TIME)
		for n in nodes:
			if is_instance_valid(n):
				n.queue_free()
	root.queue_free()
	return true


## One AnimationTiming: [frame, se, volume, tempo, flash_scope, r, g, b, power, shake].
func _anim_timing(tm: Array, anchors: Array) -> void:
	if tm.size() < 10:
		return
	var se_name: String = str(tm[1])
	if se_name != "":
		_play_anim_se(se_name, int(tm[2]), int(tm[3]))
	var flash_scope: int = int(tm[4])
	var power: float = clampf(float(tm[8]) / 31.0, 0.0, 1.0)
	if power > 0.0:
		var col := Color(float(tm[5]) / 31.0, float(tm[6]) / 31.0, float(tm[7]) / 31.0, 1.0)
		if flash_scope == 1:
			for an in anchors:
				_flash_anim_target(an["t"], col, power)
		elif flash_scope == 2:
			_flash_anim_screen(col, power)
	var shake: int = int(tm[9])
	if shake == 1:
		for an in anchors:
			_shake_anim_target(an["t"])
	elif shake == 2:
		_shake_anim_screen()


func _flash_anim_target(t, col: Color, power: float) -> void:
	var n: CanvasItem = null
	if t is BattleActor:
		n = _actor_visual(t as BattleActor)
	elif t is BattleEnemy:
		n = (t as BattleEnemy).node
	if n == null:
		return
	var prev: Color = n.modulate
	var bright := Color(1.0 + col.r * power * 2.0, 1.0 + col.g * power * 2.0, 1.0 + col.b * power * 2.0, prev.a)
	var tw := create_tween()
	tw.tween_property(n, "modulate", bright, 0.04)
	tw.tween_property(n, "modulate", prev, 0.24)


func _flash_anim_screen(col: Color, power: float) -> void:
	var rect := ColorRect.new()
	rect.color = Color(col.r, col.g, col.b, clampf(0.65 * power, 0.0, 0.85))
	rect.size = Vector2(STAGE_W, STAGE_H)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_anim_layer.add_child(rect)
	var tw := create_tween()
	tw.tween_property(rect, "modulate:a", 0.0, 0.28)
	tw.tween_callback(rect.queue_free)


func _shake_anim_screen() -> void:
	if _stage == null:
		return
	var base: Vector2 = _stage.position
	var tw := create_tween()
	for i in 6:
		var off := Vector2(randf_range(-5.0, 5.0), randf_range(-4.0, 4.0))
		tw.tween_property(_stage, "position", base + off, 0.04)
	tw.tween_callback(_layout_stage)


func _shake_anim_target(t) -> void:
	var n: Control = null
	if t is BattleEnemy:
		n = (t as BattleEnemy).node
	elif t is BattleActor:
		n = _actor_visual(t as BattleActor)
	if n == null:
		return
	var base: Vector2 = n.position
	var tw := create_tween()
	for i in 4:
		tw.tween_property(n, "position", base + Vector2(randf_range(-4.0, 4.0), 0.0), 0.04)
	tw.tween_property(n, "position", base, 0.04)


func _play_anim_se(se_name: String, volume: int, tempo: int) -> void:
	var key: String = se_name.to_lower()
	var path: String = ""
	for ext in [".wav", ".ogg", ".mp3"]:
		var p: String = BATTLE_DIR + "se/" + key + ext
		if ResourceLoader.exists(p):
			path = p
			break
	if path == "":
		return
	var stream: AudioStream = _anim_se_cache.get(path)
	if stream == null:
		stream = load(path) as AudioStream
		_anim_se_cache[path] = stream
	if stream == null:
		return
	var pl := AudioStreamPlayer.new()
	pl.stream = stream
	pl.volume_db = linear_to_db(clampf(float(volume) / 100.0, 0.01, 1.0)) - 4.0
	if tempo > 0 and tempo != 100:
		pl.pitch_scale = float(tempo) / 100.0
	add_child(pl)
	pl.finished.connect(pl.queue_free)
	pl.play()


## Show Battle Animation troop command (code 13260). allies != 0: `target`
## is an actor database id; otherwise it is an enemy index (0-based) or -1.
func _play_anim(op: Dictionary) -> void:
	var aid: int = int(op.get("id", 0))
	var target: int = int(op.get("target", 0))
	var allies: int = int(op.get("allies", 0))
	var targets: Array = []
	if allies != 0:
		if target < 0:
			for a in party:
				targets.append(a)
		else:
			var a: BattleActor = _find_actor(target)
			if a != null:
				targets.append(a)
	else:
		if target < 0:
			for e in enemies:
				targets.append(e)
		elif target < enemies.size():
			targets.append(enemies[target])
	if targets.is_empty():
		return
	if await _play_battle_anim(aid, targets):
		return
	# Fallback when the animation data is missing: pulse the battlers.
	for t in targets:
		if t is BattleActor:
			_pulse_face(t as BattleActor)
		elif t is BattleEnemy:
			_hit_enemy(t as BattleEnemy)


# ---------------------------------------------------------------------------
# Combat rules (RPG Maker 2003 formulas, see EasyRPG Algo::Calc*)
# ---------------------------------------------------------------------------

func _normal_damage(atk_val: int, def_val: int, is_crit: bool, target_defending: bool) -> int:
	var dmg: int = maxi(0, int(atk_val / 2) - int(def_val / 4))
	if is_crit:
		dmg *= 3
	if dmg > 0:
		var adj: int = maxi(1, int(4 * dmg / 10))
		dmg += randi_range(0, adj) - int(adj / 2)
	if target_defending:
		dmg = int(dmg / 2)
	return maxi(0, dmg)


func _hit_chance(src, tgt) -> float:
	var chance: float = 100.0 - clampf(float(int(tgt.agi) - int(src.agi)) * 1.5, 0.0, 35.0)
	return clampf(chance, 50.0, 100.0)


func _skill_cost(src, sk: Dictionary) -> int:
	if int(sk.get("sp_type", 0)) == 1:
		return int(int(src.max_sp) * int(sk.get("sp_percent", 0)) / 100)
	return int(sk.get("sp_cost", 0))


func _skill_targets_enemies(sk: Dictionary) -> bool:
	var scope: int = int(sk.get("scope", 0))
	return scope == 0 or scope == 1


func _skill_effect(src, tgt, sk: Dictionary) -> int:
	var p: int = int(sk.get("power", 0))
	var pr: int = int(sk.get("physical_rate", 0))
	var mr: int = int(sk.get("magical_rate", 0))
	var effect: int = p + int(pr * int(src.atk) / 20) + int(mr * int(src.spi) / 40)
	if _skill_targets_enemies(sk) and not bool(sk.get("ignore_defense", false)):
		effect -= int(pr * int(tgt.dfn) / 40) + int(mr * int(tgt.spi) / 80)
	effect = maxi(0, effect)
	var v: int = int(sk.get("variance", 0))
	if v > 0 and effect > 0:
		var adj: int = maxi(1, int(v * effect / 10))
		effect += randi_range(0, adj) - int(adj / 2)
	if bool(tgt.defending):
		effect = int(effect / 2)
	return maxi(0, effect)


func _apply_damage(tgt, dmg: int) -> void:
	tgt.hp = maxi(0, int(tgt.hp) - dmg)
	if int(tgt.hp) <= 0:
		tgt.alive = false
		if tgt is BattleEnemy:
			var en := tgt as BattleEnemy
			if en.node != null and not en.dead:
				en.dead = true
				var tw := create_tween()
				tw.tween_property(en.node, "modulate:a", 0.0, 0.35)
		elif tgt is BattleActor:
			# EasyRPG: dead ally plays the Dead pose and holds its last frame.
			var ac := tgt as BattleActor
			ac.pose_lock = true
			_set_actor_pose(ac, 4)


func _random_living_actor() -> BattleActor:
	var alive: Array[BattleActor] = []
	for a in party:
		if a.alive:
			alive.append(a)
	if alive.is_empty():
		return null
	return alive[randi() % alive.size()]


func _random_living_enemy() -> BattleEnemy:
	var alive: Array[BattleEnemy] = []
	for e in enemies:
		if e.alive:
			alive.append(e)
	if alive.is_empty():
		return null
	return alive[randi() % alive.size()]


func _on_battler_down(battler) -> void:
	if battler is BattleEnemy:
		SFX.play_enemy_death()
		await _say("%s was defeated!" % str(battler.display_name), 0.7)
	else:
		SFX.play_cancel()
		await _say("%s was knocked out!" % str(battler.display_name), 0.7)


func _do_attack(src, tgt) -> void:
	await _say("%s attacks!" % str(src.display_name), 0.45)
	if src is BattleActor:
		_lunge_actor(src as BattleActor)
	else:
		_lunge_enemy(src as BattleEnemy)
	# RPG_RT: basic Attack uses the actor/enemy unarmed battle animation.
	var anim_id: int = int(src.unarmed_animation)
	if anim_id <= 0:
		anim_id = 180 if src is BattleActor else 1
	var played: bool = false
	if tgt != null and bool(tgt.alive):
		played = await _play_battle_anim(anim_id, [tgt])
	if not played:
		SFX.play_attack()
		await _sleep(0.15)
	if src is BattleActor:
		_actor_finish_pose(src as BattleActor)
	if tgt == null or not bool(tgt.alive):
		return
	if randf() * 100.0 >= _hit_chance(src, tgt):
		SFX.play_cancel()
		await _say("%s evaded the attack!" % str(tgt.display_name), 0.7)
		return
	var is_crit: bool = bool(src.crit) and randi_range(1, 100) <= int(src.crit_chance)
	var dmg: int = _normal_damage(int(src.atk), int(tgt.dfn), is_crit, bool(tgt.defending))
	_apply_damage(tgt, dmg)
	if tgt is BattleEnemy:
		_hit_enemy(tgt as BattleEnemy)
	else:
		_hit_actor_slot(tgt as BattleActor)
	SFX.play_hurt()
	if is_crit:
		await _say("Critical hit!", 0.5)
	if dmg <= 0:
		await _say("%s took no damage!" % str(tgt.display_name), 0.7)
	else:
		await _say("%s takes %d damage!" % [str(tgt.display_name), dmg], 0.7)
	if not bool(tgt.alive):
		await _on_battler_down(tgt)


func _do_skill(src, sk: Dictionary, targets: Array) -> void:
	await _say("%s uses %s!" % [str(src.display_name), str(sk.get("name", "Skill"))], 0.55)
	if src is BattleActor:
		# EasyRPG Skill::GetSourcePose: battler_animation_data[actor id - 1].pose,
		# else Pose_Skill (3). Mario/Luigi use their own Jump/Fire Ball poses.
		var pose_idx: int = 3
		var poses: Array = sk.get("poses", [])
		var aidx: int = int((src as BattleActor).id) - 1
		if aidx >= 0 and aidx < poses.size():
			pose_idx = int(poses[aidx])
		_cast_actor(src as BattleActor, pose_idx)
	else:
		_lunge_enemy(src as BattleEnemy)
	# RPG_RT: the skill's battle animation plays on its targets.
	var played: bool = await _play_battle_anim(int(sk.get("animation_id", 0)), targets)
	if not played:
		SFX.play_attack()
		await _sleep(0.12)
	if src is BattleActor:
		_actor_finish_pose(src as BattleActor)
	# Support Specials use a simple effect until status effects exist.
	var support_kind: String = _special_support_kind(int(sk.get("id", 0)))
	if support_kind != "":
		await _do_special_support(src, sk, support_kind, targets)
		return
	var is_heal: bool = not _skill_targets_enemies(sk)
	for t in targets:
		if t == null or not bool(t.alive):
			continue
		var effect: int = _skill_effect(src, t, sk)
		if is_heal:
			if bool(sk.get("affect_hp", true)):
				var before: int = int(t.hp)
				t.hp = mini(int(t.max_hp), int(t.hp) + effect)
				await _say("%s recovers %d HP!" % [str(t.display_name), int(t.hp) - before], 0.65)
			if bool(sk.get("affect_sp", false)):
				var before_sp: int = int(t.sp)
				t.sp = mini(int(t.max_sp), int(t.sp) + effect)
				await _say("%s recovers %d SP!" % [str(t.display_name), int(t.sp) - before_sp], 0.65)
		else:
			if randf() * 100.0 >= float(int(sk.get("hit", 100))):
				SFX.play_cancel()
				await _say("%s evaded the attack!" % str(t.display_name), 0.7)
				continue
			_apply_damage(t, effect)
			if t is BattleEnemy:
				_hit_enemy(t as BattleEnemy)
			else:
				_hit_actor_slot(t as BattleActor)
			SFX.play_hurt()
			if effect <= 0:
				await _say("%s took no damage!" % str(t.display_name), 0.7)
			else:
				await _say("%s takes %d damage!" % [str(t.display_name), effect], 0.7)
			# Luigi's Starlight (127) also removes some enemy SP.
			if int(sk.get("id", 0)) == 127 and t is BattleEnemy and int(t.sp) > 0:
				var sp_lost: int = maxi(1, int(t.sp) / 4)
				t.sp -= sp_lost
				await _say("%s loses %d SP!" % [str(t.display_name), sp_lost], 0.65)
			if not bool(t.alive):
				await _on_battler_down(t)


## Simple effects for the support Specials (the battle system has no status
## effects yet). Maps the SMRPGSS skill id to an effect name.
func _special_support_kind(sid: int) -> String:
	match sid:
		325:
			return "refresh"
		108:
			return "neutralize"
		338:
			return "cure"
		339:
			return "cleanse"
		128:
			return "regenerate"
		336:
			return "debilitate"
	return ""


func _do_special_support(src, sk: Dictionary, kind: String, targets: Array) -> void:
	match kind:
		"refresh":
			# Refresh: all allies recover 20% of max SP.
			for t in targets:
				if t == null or not bool(t.alive) or int(t.max_sp) <= 0:
					continue
				var before: int = int(t.sp)
				t.sp = mini(int(t.max_sp), int(t.sp) + maxi(1, int(t.max_sp) / 5))
				await _say("%s recovers %d SP!" % [str(t.display_name), int(t.sp) - before], 0.65)
		"cure":
			# Cure: all allies recover 30% of max HP.
			for t in targets:
				if t == null or not bool(t.alive):
					continue
				var before: int = int(t.hp)
				t.hp = mini(int(t.max_hp), int(t.hp) + maxi(1, int(t.max_hp) * 3 / 10))
				_pulse_face(t as BattleActor)
				await _say("%s recovers %d HP!" % [str(t.display_name), int(t.hp) - before], 0.65)
		"cleanse":
			# Cleanse: all allies recover 20% of max HP and lose status effects.
			for t in targets:
				if t == null or not bool(t.alive):
					continue
				var before: int = int(t.hp)
				t.hp = mini(int(t.max_hp), int(t.hp) + maxi(1, int(t.max_hp) / 5))
				_pulse_face(t as BattleActor)
				await _say("%s recovers %d HP!" % [str(t.display_name), int(t.hp) - before], 0.65)
		"regenerate":
			# Regenerate: all allies' SP becomes full.
			for t in targets:
				if t == null or not bool(t.alive) or int(t.max_sp) <= 0:
					continue
				t.sp = int(t.max_sp)
				await _say("%s's SP is full!" % str(t.display_name), 0.65)
		"neutralize":
			# Neutralize: all enemies lose their guard and 20% of their attack.
			var any: bool = false
			for t in targets:
				if t == null or not bool(t.alive) or not (t is BattleEnemy):
					continue
				var en := t as BattleEnemy
				en.defending = false
				en.atk = maxi(1, int(en.atk * 4 / 5))
				any = true
				await _say("%s lost its guard!" % str(en.display_name), 0.65)
			if not any:
				await _say("Nothing to neutralize!", 0.7)
		"debilitate":
			# Debilitate: one enemy loses 25% of every stat.
			for t in targets:
				if t == null or not bool(t.alive) or not (t is BattleEnemy):
					continue
				var en2 := t as BattleEnemy
				en2.atk = maxi(1, int(en2.atk * 3 / 4))
				en2.dfn = maxi(1, int(en2.dfn * 3 / 4))
				en2.spi = maxi(1, int(en2.spi * 3 / 4))
				en2.agi = maxi(1, int(en2.agi * 3 / 4))
				await _say("%s feels weaker!" % str(en2.display_name), 0.7)


func _do_item(actor: BattleActor, item_id: int, target) -> void:
	var it: Dictionary = items_db.get(str(item_id), {})
	if it.is_empty():
		return
	var key: String = str(item_id)
	var cnt: int = int(PORT_EVENTS.items.get(key, 0))
	if cnt > 0:
		cnt -= 1
		if cnt <= 0:
			PORT_EVENTS.items.erase(key)
		else:
			PORT_EVENTS.items[key] = cnt
	await _say("%s uses %s!" % [actor.display_name, str(it.get("name", "Item"))], 0.55)
	SFX.play_ok()
	if actor.alive:
		_set_actor_pose(actor, 11)
	if int(it.get("type", 0)) == 6:
		if not (target is BattleActor) or not bool(target.alive):
			target = actor
		var heal: int = int(it.get("recover_hp", 0)) + int(it.get("recover_hp_rate", 0)) * int(target.max_hp) / 100
		var sp_heal: int = int(it.get("recover_sp", 0)) + int(it.get("recover_sp_rate", 0)) * int(target.max_sp) / 100
		if heal > 0:
			var before: int = int(target.hp)
			target.hp = mini(int(target.max_hp), int(target.hp) + heal)
			_pulse_face(target as BattleActor)
			await _say("%s recovers %d HP!" % [str(target.display_name), int(target.hp) - before], 0.7)
		if sp_heal > 0:
			var before_sp: int = int(target.sp)
			target.sp = mini(int(target.max_sp), int(target.sp) + sp_heal)
			await _say("%s recovers %d SP!" % [str(target.display_name), int(target.sp) - before_sp], 0.7)
		if heal <= 0 and sp_heal <= 0:
			await _say("Nothing happened!", 0.6)
	else:
		var sk: Dictionary = skills_db.get(str(int(it.get("skill_id", 0))), {})
		if not sk.is_empty() and target != null:
			await _do_skill(actor, sk, [target])


func _do_escape(actor: BattleActor) -> void:
	await _say("%s tries to escape!" % actor.display_name, 0.5)
	var pa: float = 0.0
	var pn: float = 0.0
	var ea: float = 0.0
	var en: float = 0.0
	for a in party:
		if a.alive:
			pa += float(a.agi)
			pn += 1.0
	for e in enemies:
		if e.alive:
			ea += float(e.agi)
			en += 1.0
	if pn <= 0.0 or en <= 0.0:
		return
	var chance: float = clampf(50.0 + (pa / pn - ea / en) * 3.0, 15.0, 95.0)
	if randf() * 100.0 < chance:
		SFX.play_escaped()
		# EasyRPG: all actors play the Walking Right pose while escaping.
		for a in party:
			if a.alive:
				_set_actor_pose(a, 9)
		await _say("Escaped successfully!", 0.7)
		_finish("escape")
	else:
		await _say("Couldn't escape!", 0.7)


func _do_transform(enemy: BattleEnemy, new_id: int) -> void:
	var t: Dictionary = enemies_db.get(str(new_id), {})
	if t.is_empty():
		return
	var old_name: String = enemy.display_name
	await _say("%s uses Multiply!" % old_name, 0.55)
	if enemy.node != null:
		_lunge_enemy(enemy)
	await _sleep(0.12)
	enemy.id = new_id
	enemy.display_name = str(t.get("name", old_name))
	enemy.max_hp = maxi(1, int(t.get("hp", enemy.max_hp)))
	enemy.hp = clampi(enemy.hp, 1, enemy.max_hp)
	enemy.max_sp = int(t.get("sp", 0))
	enemy.sp = enemy.max_sp
	enemy.atk = int(t.get("attack", 0))
	enemy.dfn = int(t.get("defense", 0))
	enemy.spi = int(t.get("spirit", 0))
	enemy.agi = int(t.get("agility", 0))
	enemy.crit = bool(t.get("critical_hit", false))
	enemy.crit_chance = int(t.get("critical_hit_chance", 0))
	enemy.exp = int(t.get("exp", 0))
	enemy.gold = int(t.get("gold", 0))
	enemy.drop_id = int(t.get("drop_id", 0))
	enemy.drop_prob = int(t.get("drop_prob", 0))
	enemy.actions = t.get("actions", [])
	enemy.battler_name = str(t.get("battler_name", ""))
	if enemy.node != null:
		var tex: Texture2D = _load_monster(enemy.battler_name)
		if tex != null:
			enemy.node.texture = tex
			var sz: Vector2 = tex.get_size() * 1.7
			enemy.node.size = sz
			enemy.node.pivot_offset = Vector2(sz.x * 0.5, sz.y * 0.5)
	await _say("%s turned into %s!" % [old_name, enemy.display_name], 0.8)


func _enemy_action_ok(enemy: BattleEnemy, a: Dictionary) -> bool:
	var ct: int = int(a.get("condition_type", 0))
	match ct:
		0:
			return true
		1:
			var sw: bool = bool(PORT_EVENTS.switches.get(int(a.get("switch_id", 1)), false))
			if bool(a.get("switch_on", false)) and sw:
				return true
			if bool(a.get("switch_off", false)) and not sw:
				return true
			return false
		2:
			return _check_turns(enemy.turn_count + 1, int(a.get("condition_param1", 0)), int(a.get("condition_param2", 0)))
		4:
			var pct: int = 100 * enemy.hp / maxi(1, enemy.max_hp)
			var lo: int = int(a.get("condition_param1", 0))
			var hi: int = int(a.get("condition_param2", 100))
			if hi < lo:
				var tmp: int = lo
				lo = hi
				hi = tmp
			return pct >= lo and pct <= hi
	return false


func _choose_enemy_action(enemy: BattleEnemy) -> Dictionary:
	var valid: Array = []
	for a in enemy.actions:
		if _enemy_action_ok(enemy, a):
			valid.append(a)
	if valid.is_empty():
		return {"kind": "attack"}
	var total: float = 0.0
	for a in valid:
		total += maxf(1.0, float(int(a.get("rating", 50))))
	var roll: float = randf() * total
	var pick: Dictionary = valid[0]
	for a in valid:
		roll -= maxf(1.0, float(int(a.get("rating", 50))))
		if roll <= 0.0:
			pick = a
			break
	var kind: int = int(pick.get("kind", 0))
	if kind == 0:
		match int(pick.get("basic", 0)):
			0:
				return {"kind": "attack"}
			1:
				return {"kind": "defend"}
			2:
				return {"kind": "flee"}
			_:
				return {"kind": "nothing"}
	elif kind == 1:
		var sid: int = int(pick.get("skill_id", 0))
		var sk: Dictionary = skills_db.get(str(sid), {})
		if sk.is_empty():
			return {"kind": "attack"}
		if enemy.sp < _skill_cost(enemy, sk):
			return {"kind": "attack"}
		return {"kind": "skill", "skill_id": sid}
	elif kind == 2:
		return {"kind": "transform", "enemy_id": int(pick.get("enemy_id", 0))}
	return {"kind": "attack"}


func _perform_enemy(enemy: BattleEnemy, act: Dictionary) -> void:
	match str(act.get("kind", "attack")):
		"attack":
			var t: BattleActor = _random_living_actor()
			if t != null:
				await _do_attack(enemy, t)
		"defend":
			enemy.defending = true
			await _say("%s is on guard!" % enemy.display_name, 0.7)
		"flee":
			enemy.alive = false
			if enemy.node != null:
				enemy.node.visible = false
			await _say("%s ran away!" % enemy.display_name, 0.8)
		"nothing":
			await _say("%s does nothing." % enemy.display_name, 0.6)
		"skill":
			var sid: int = int(act.get("skill_id", 0))
			var sk: Dictionary = skills_db.get(str(sid), {})
			if sk.is_empty():
				return
			enemy.sp = maxi(0, enemy.sp - _skill_cost(enemy, sk))
			var scope: int = int(sk.get("scope", 0))
			var targets: Array = []
			if _skill_targets_enemies(sk):
				if scope == 1:
					for a in party:
						if a.alive:
							targets.append(a)
				else:
					var t: BattleActor = _random_living_actor()
					if t != null:
						targets.append(t)
			else:
				targets.append(enemy)
			if not targets.is_empty():
				await _do_skill(enemy, sk, targets)
		"transform":
			await _do_transform(enemy, int(act.get("enemy_id", 0)))


func _perform_party(actor: BattleActor, action: Dictionary) -> void:
	match str(action.get("kind", "attack")):
		"attack":
			var t = action.get("target")
			if t == null or not bool(t.alive):
				t = _random_living_enemy()
			if t != null:
				await _do_attack(actor, t)
		"defend":
			actor.defending = true
			_set_actor_pose(actor, 7)
			SFX.play_ok()
			await _say("%s is on guard!" % actor.display_name, 0.7)
		"escape":
			await _do_escape(actor)
		"skill":
			var sid: int = int(action.get("skill_id", 0))
			var sk: Dictionary = skills_db.get(str(sid), {})
			if sk.is_empty():
				return
			var cost: int = _skill_cost(actor, sk)
			if cost > actor.sp:
				SFX.play_buzzer()
				await _say("%s does not have enough SP!" % actor.display_name, 0.7)
				return
			actor.sp = maxi(0, actor.sp - cost)
			var targets: Array = []
			if bool(action.get("all", false)):
				if _skill_targets_enemies(sk):
					for e in enemies:
						if e.alive:
							targets.append(e)
				else:
					for a in party:
						if a.alive:
							targets.append(a)
			else:
				var t = action.get("target")
				if t == null or not bool(t.alive):
					if _skill_targets_enemies(sk):
						t = _random_living_enemy()
					else:
						t = actor
				if t != null:
					targets.append(t)
			await _do_skill(actor, sk, targets)
		"item":
			var t = action.get("target")
			if t == null:
				t = actor
			await _do_item(actor, int(action.get("item_id", 0)), t)


## Game-over sequence: hide the RPG Maker battle UI, scroll in the FAILED
## banner, dim the screen and offer Continue? with a 20 second countdown.
## Returns true when the player picks Yes (party revived, battle resumes).
func _run_fail_sequence() -> bool:
	state = State.END
	_busy = false
	_menu_mode = ""
	_menu_items = []
	_clear_msg()
	_msg_panel.visible = false
	_menu_panel.visible = false
	_enemy_cursor.visible = false
	_ally_cursor_idx = -1
	_party_layer.visible = false
	# "You Failed!" music plays while the FAILED text scrolls in and stays.
	if _fail_music == null:
		_fail_music = _make_fail_music(FAILED_MUSIC)
	if _fail_music != null:
		_fail_music.play()
	if _fail_image != null and _fail_image.texture != null:
		_fail_image.visible = true
		_fail_image.modulate.a = 1.0
		_fail_image.position = Vector2((STAGE_W - _fail_image.size.x) * 0.5, STAGE_H)
		var target_y: float = (STAGE_H - _fail_image.size.y) * 0.5
		var banner := create_tween()
		banner.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		banner.tween_property(_fail_image, "position:y", target_y, 1.5)
		await banner.finished
	# Keep the FAILED text on screen until the music finishes.
	if _fail_music != null:
		var music_len: float = 0.0
		if _fail_music.stream != null:
			music_len = _fail_music.stream.get_length()
		var waited: float = 0.0
		while _fail_music.playing and waited < music_len + 0.5 and is_inside_tree():
			await get_tree().process_frame
			waited += get_process_delta_time()
		_fail_music.stop()
	# The FAILED text disappears before the Continue? prompt shows.
	if _fail_image != null and _fail_image.visible:
		var hide_banner := create_tween()
		hide_banner.tween_property(_fail_image, "modulate:a", 0.0, 0.4)
		await hide_banner.finished
		_fail_image.visible = false
		_fail_image.modulate.a = 1.0
	if _fail_dim != null:
		_fail_dim.visible = true
		_fail_dim.modulate.a = 0.0
		var dim := create_tween()
		dim.tween_property(_fail_dim, "modulate:a", 1.0, 0.6)
		await dim.finished
	_fail_idx = 0
	_fail_choice = -1
	_fail_time = FAIL_SECONDS
	_fail_flash_t = 0.0
	_update_fail_ui()
	_fail_panel.visible = true
	# Continue? music plays while the prompt and countdown are shown.
	if _continue_music == null:
		_continue_music = _make_fail_music(CONTINUE_MUSIC)
	if _continue_music != null:
		_continue_music.play()
	_fail_active = true
	while _fail_active and _fail_time > 0.0 and is_inside_tree():
		await get_tree().process_frame
		_fail_time = maxf(0.0, _fail_time - get_process_delta_time())
	_fail_active = false
	if _continue_music != null:
		_continue_music.stop()
	var choice: int = _fail_choice
	if choice < 0:
		# Time ran out: No (game over).
		choice = 1
	_fail_panel.visible = false
	if choice == 0:
		var out := create_tween()
		out.tween_property(_fail_dim, "modulate:a", 0.0, 0.4)
		await out.finished
		_fail_dim.visible = false
		_revive_party_after_fail()
		return true
	# No: pop up the GAME OVER image and play the Game Over music.
	if _gameover_image != null and _gameover_image.texture != null:
		_gameover_image.visible = true
		_gameover_image.modulate.a = 0.0
		_gameover_image.pivot_offset = _gameover_image.size * 0.5
		_gameover_image.scale = Vector2(0.5, 0.5)
		var pop := create_tween()
		pop.set_parallel(true)
		pop.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		pop.tween_property(_gameover_image, "scale", Vector2(1, 1), 0.35)
		pop.tween_property(_gameover_image, "modulate:a", 1.0, 0.2)
		await pop.finished
	if _fail_music == null:
		_fail_music = _make_fail_music(GAME_OVER_MUSIC)
	if _fail_music != null:
		var go_stream = load(GAME_OVER_MUSIC)
		if go_stream is AudioStream and _fail_music.stream != go_stream:
			_fail_music.stop()
			_fail_music.stream = go_stream
		_fail_music.play()
		# Keep the GAME OVER image up until the music finishes.
		var go_len: float = 0.0
		if _fail_music.stream != null:
			go_len = _fail_music.stream.get_length()
		var go_wait: float = 0.0
		while _fail_music.playing and go_wait < go_len + 0.5 and is_inside_tree():
			await get_tree().process_frame
			go_wait += get_process_delta_time()
		_fail_music.stop()
	return false


## Yes on Continue?: bring every party member back at full HP and resume.
func _revive_party_after_fail() -> void:
	for a in party:
		a.alive = true
		a.hp = a.max_hp
		a.atb = 0.0
		a.defending = false
		if a.sprite != null:
			a.sprite.visible = true
			_set_actor_pose(a, 0)
	_party_layer.visible = true
	_refresh_party_ui()
	if _music_player != null:
		_music_player.play()
	_battle_over = false
	_busy = false
	state = State.ATB


## No on Continue?: game over. Go to the save menu, then back to the main menu.
func _game_over_to_save_menu() -> void:
	_clear_msg()
	_msg_panel.visible = false
	_menu_panel.visible = false
	_enemy_cursor.visible = false
	_party_layer.visible = false
	# Do not resume the map battle after the game over.
	PORT_EVENTS.pending_battle = {}
	PORT_EVENTS.battle_resume = {}
	SaveManager.save_menu_mode = "save"
	_black_fade.visible = true
	if _black_fade.modulate.a < 1.0:
		var tw := create_tween()
		tw.tween_property(_black_fade, "modulate:a", 1.0, 0.6)
		await tw.finished
	if is_inside_tree():
		get_tree().change_scene_to_file("res://scenes/ui/save_menu.tscn")


# ---------------------------------------------------------------------------
# Battle end
# ---------------------------------------------------------------------------

func _finish(result: String) -> void:
	if _battle_over:
		return
	_battle_over = true
	state = State.END
	_menu_mode = ""
	_menu_panel.visible = false
	_enemy_cursor.visible = false
	_ally_cursor_idx = -1
	if _music_player != null:
		_music_player.stop()
	if result == "win":
		SFX.play_victory()
		for a in party:
			if a.alive:
				_set_actor_pose(a, 10)
		var total_exp: int = 0
		var total_gold: int = 0
		var drops: Array[int] = []
		for e in enemies:
			var db: Dictionary = enemies_db.get(str(e.id), {})
			total_exp += int(db.get("exp", 0))
			total_gold += int(db.get("gold", 0))
			var did: int = int(db.get("drop_id", 0))
			var prob: int = int(db.get("drop_prob", 0))
			if did > 0 and prob > 0 and randi_range(1, 100) <= prob:
				drops.append(did)
		await _sleep(0.5)
		if total_exp > 0:
			await _say("Got %d EXP!" % total_exp, 0.9)
		if total_gold > 0:
			PORT_EVENTS.gold += total_gold
			await _say("Got %d Gold!" % total_gold, 0.9)
		for did in drops:
			var ids: String = str(did)
			PORT_EVENTS.items[ids] = int(PORT_EVENTS.items.get(ids, 0)) + 1
			var item_name: String = str(items_db.get(ids, {}).get("name", "Item"))
			await _say("Got %s!" % item_name, 0.9)
		await _sleep(0.4)
	elif result == "lose":
		var keep_going: bool = await _run_fail_sequence()
		if keep_going:
			return
		await _game_over_to_save_menu()
		return
	_after_battle(result)


## Back to the map after a battle. For port events the script resumes at the
## win / escape / defeat handler; defeat mode 0 respawns at the map spawn.
func _after_battle(result: String) -> void:
	if not _is_port:
		get_tree().change_scene_to_file("res://scenes/levels/level_1.tscn")
		return
	var cfg: Dictionary = _port_cfg
	var map_id: int = int(cfg.get("map_id", 8))
	var pc: int = int(cfg.get("win_pc", 0))
	if result == "escape":
		pc = int(cfg.get("esc_pc", 0))
	elif result == "lose":
		pc = int(cfg.get("def_pc", 0))
	var hero := Vector2i(int(cfg.get("hero_x", -1)), int(cfg.get("hero_y", -1)))
	PORT_EVENTS.complete_battle(result, pc, map_id, hero, int(cfg.get("defeat", 0)))
	get_tree().change_scene_to_file("res://scenes/levels/level_1.tscn")
