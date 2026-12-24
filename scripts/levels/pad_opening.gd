extends Node
## Replays the SMRPGSS opening cutscene of map 10 (Mario's Pad - Inside) and
## keeps the map's small events: dresser / key messages, the light switches,
## the Luigi talk event and the line at the front door.
## Started by scripts/levels/port_level.gd when map 10 loads.
##
## Source: Map0010 events (Start #3, Luigi #4, dressers #1/#5/#6/#7, key #8,
## light switches #9/#10, door #12) and common events 85, 86, 90.

const OPENING_DIR: String = "res://assets/port/map_10/opening/"
## New jump sound (Mario and Luigi only); replaces the old jump.wav.
const JUMP_SFX: String = "res://assets/audio/8d82b5_Superstar_Saga_Jump_Sound_Effect.mp3"
## The new jump file is quiet, so it gets extra loudness.
const JUMP_SFX_BOOST_DB: float = 12.0
const TILE: int = 48
const WALK_TIME: float = 0.125
const HOP_TIME: float = 0.32
const HOP_HEIGHT: float = 22.0
const CHARSET_SCALE: Vector2 = Vector2(2.0, 2.0)
const CHARSET_OFFSET: Vector2 = Vector2(0, -4)
const EMOTE_SCALE: float = 3.0
const DIALOGUE_SCENE: String = "res://scenes/ui/dialogue_box.tscn"

const LUIGI_COLOR := Color(0.55, 0.8, 1.0)
const MARIO_COLOR := Color(1.0, 0.45, 0.4)
const NARRATOR_COLOR := Color(1.0, 0.85, 0.2)
const NARRATOR_NAME := "Mario's Pad"

const LUIGI_START := Vector2i(5, 6)
const LUIGI_END := Vector2i(31, 6)

const SHEET_MARIO := "charset_mlss_mario.png"
const SHEET_LUIGI := "charset_luigi.png"
const SHEET_LUIGI_EXPR := "charset_luigi_expressions.png"

## Map switches kept for the whole play session (RM2k switches 3, 25, 2).
static var opening_done: bool = false
static var luigi_talk_done: bool = false

## Tests: shorten every wait and close dialogue lines automatically.
var fast_forward: bool = false
var cutscene_running: bool = false

var _level = null
var _dialogue: Control = null
var _fx: Node2D = null
var _flicker: ColorRect = null
var _luigi: AnimatedSprite2D = null
var _luigi_dir: String = "down"
var _hero_sheet: String = SHEET_MARIO
var _hero_block: int = 0
var _say_active: bool = false
var _event_active: bool = false

# Cutscene walk routes (tile steps).
const LUIGI_RUN: Array[Vector2i] = [
	Vector2i(0, 1), Vector2i(0, 1),
	Vector2i(1, 0), Vector2i(1, 0), Vector2i(1, 0), Vector2i(1, 0), Vector2i(1, 0),
	Vector2i(0, -1), Vector2i(0, -1),
	Vector2i(1, 0), Vector2i(1, 0), Vector2i(1, 0),
	Vector2i(0, 1), Vector2i(0, 1), Vector2i(0, 1), Vector2i(0, 1),
]
const LUIGI_TO_BEDROOM: Array[Vector2i] = [
	Vector2i(0, 1), Vector2i(0, 1), Vector2i(0, 1), Vector2i(0, 1), Vector2i(0, 1), Vector2i(0, 1), Vector2i(0, 1),
]


func setup(level, dialogue_parent: CanvasLayer) -> void:
	_level = level
	_dialogue = load(DIALOGUE_SCENE).instantiate()
	_dialogue.name = "DialogueBox"
	_dialogue.visible = false
	dialogue_parent.add_child(_dialogue)
	_fx = Node2D.new()
	_fx.name = "PadFx"
	_fx.z_index = 20
	_level.add_child(_fx)
	_build_flicker(dialogue_parent)
	if not opening_done:
		cutscene_running = true
		_refresh_lock()
		_start_opening.call_deferred()
	else:
		_restore_after_opening()


## Coming back to the pad: switch 2 is still ON until Luigi is talked to.
func _restore_after_opening() -> void:
	if not luigi_talk_done:
		_place_luigi(LUIGI_START, "left", SHEET_LUIGI, 0)


func _start_opening() -> void:
	cutscene_running = true
	opening_done = false
	_refresh_lock()
	await _play_opening()
	cutscene_running = false
	opening_done = true
	_refresh_lock()
	AccessibilityManager.announce("Luigi is waiting by the door. Talk to him to hear the plan.")


# ---------------------------------------------------------------------------
# Input hooks (called by port_level.gd)
# ---------------------------------------------------------------------------

## RM2k OK pressed: true when this event consumed the press.
func handle_action(front: Vector2i, player_cell: Vector2i) -> bool:
	if cutscene_running or _say_active or _event_active:
		return false
	match front:
		Vector2i(10, 5), Vector2i(11, 5):
			_inspect("Mario's dresser.")
			return true
		Vector2i(12, 5), Vector2i(13, 5):
			_inspect("Luigi's dresser.")
			return true
		Vector2i(16, 5):
			_inspect("The key to Star Haven... It was given\nto Mario as a present for saving Star Haven.")
			return true
		Vector2i(5, 5), Vector2i(6, 5):
			_flicker_lights()
			return true
	var lcell := _luigi_cell()
	if not luigi_talk_done and lcell != Vector2i(-1, -1):
		if front == lcell or player_cell == lcell:
			_start_luigi_talk()
			return true
	return false


## Hero stepped on the front door tile: true = travel straight away.
func handle_exit(ex: Dictionary) -> bool:
	if cutscene_running or _say_active or _event_active:
		return false
	if luigi_talk_done:
		return true
	_door_line(ex)
	return false


# ---------------------------------------------------------------------------
# The opening cutscene (map event "Start", 62 commands)
# ---------------------------------------------------------------------------

func _play_opening() -> void:
	# Mario is asleep in bed (3,6) facing up; Luigi stands beside him at (5,6)
	# and looks at him (event page direction = left).
	_level._facing_direction = "up"
	_set_hero_charset(SHEET_MARIO, 0)
	_place_luigi(LUIGI_START, "left", SHEET_LUIGI, 0)
	await _wait(0.2)

	# Mario snores; ZzZz bubbles twice.
	_se("sleep")
	await _emote("hero", "zzz", 1.2)
	await _emote("hero", "zzz", 1.2)

	# Luigi jumps to wake him up, then calls him.
	_se("jump")
	await _hop(_luigi, HOP_HEIGHT, HOP_TIME)
	await _wait(0.1)
	await _voice_line("luigi_8")
	await _wait(1.1)

	# Still asleep: ZzZz twice again.
	_se("sleep")
	await _emote("hero", "zzz", 1.2)
	await _emote("hero", "zzz", 1.2)
	_se("jump")
	await _hop(_luigi, HOP_HEIGHT, HOP_TIME)
	await _wait(0.1)
	await _voice_line("luigi_7")
	_luigi_dir = "down"
	_apply_luigi_charset(SHEET_LUIGI_EXPR, 1)

	# Still asleep: third ZzZz round.
	_se("sleep")
	await _emote("hero", "zzz", 1.2)
	await _emote("hero", "zzz", 1.2)
	await _wait(0.5)
	await _voice_line("luigi_9")
	_se("jump")
	await _hop(_luigi, HOP_HEIGHT, HOP_TIME)
	_se("jump")
	await _hop(_luigi, HOP_HEIGHT, HOP_TIME)
	await _emote("luigi", "angry", 1.0)
	await _wait(0.3)

	# Luigi: "Mario! Wake Up!"
	await _say("Luigi", ["Mario! Wake Up!"])

	# Mario wakes up with a jump out of bed.
	_level._facing_direction = "right"
	_set_hero_charset(SHEET_MARIO, 0)
	await _wait(0.1)
	_se("dx_jump2")
	_se("mario_eep")
	_se("jump", -4.0)
	await _wait(0.15)
	_set_hero_charset("charset_mario3b.png", 3)
	await _hop(_level._player, HOP_HEIGHT, HOP_TIME)
	_set_hero_charset("charset_mariosts.png", 0)
	await _wait(1.0)

	# Mario: "Oh-! Sorry, Luigi... I-a Must've Been Dreaming."
	await _say("Mario", ["Oh-! Sorry, Luigi...", "I-a Must've Been Dreaming."])

	# Luigi jumps in shock, then scolds him.
	_se("luigi_mamamia")
	await _emote("luigi", "exclaim", 0.9)
	# Luigi scolds him, then gets to the point.
	await _say("Luigi", ["Mamma Mia! You Sleep Like-a Stone!",
		"I've Been Calling You For Five Minutes!"])
	await _say("Luigi", ["Anyway, Breakfast is Currently Ready."])

	# Mario: "Heh... Thanks, Bro. I guess I stayed up too late polishing my-a Cap."
	await _say("Mario", ["Heh... Thanks, Bro. I guess I stayed up",
		"too late polishing my-a Cap."])

	# Luigi runs across the room and turns to Mario.
	_luigi_dir = "down"
	_apply_luigi_charset(SHEET_LUIGI, 0)
	await _luigi_walk(LUIGI_RUN)
	_luigi_face("left")
	await _wait(0.6)

	# Short Luigi animation: he turns down, giggles, then walks out of view
	# with his normal walk sprite. The cutscene ends right after it.
	_luigi_dir = "down"
	_apply_luigi_charset(SHEET_LUIGI_EXPR, 4)
	await _voice_line("mk64_luigi05")
	await _wait(0.4)
	_apply_luigi_charset(SHEET_LUIGI, 0)
	await _luigi_walk(LUIGI_TO_BEDROOM)
	await _wait(0.2)
	# Luigi is now at the front door (31,6), waiting to be talked to.
	_place_luigi(LUIGI_END, "down", SHEET_LUIGI, 0)


# ---------------------------------------------------------------------------
# Map events after the cutscene
# ---------------------------------------------------------------------------

func _start_luigi_talk() -> void:
	if _event_active or luigi_talk_done:
		return
	_event_active = true
	_refresh_lock()
	await _wait(0.3)
	_se("mario_gibberish")
	await _hero_expression("argue")
	await _hero_expression("argue")
	_se("mario_gibberish")
	await _wait(0.3)
	_se("luigi_19")
	await _emote("luigi", "ask", 0.9)
	await _wait(0.3)
	await _say("Luigi", ["Huh? \\|", "You think the Princess was kidnapped?"])
	await _wait(0.2)
	await _hero_jump()
	await _wait(0.2)
	await _say("Luigi", ["No, not that Mario. Today we're going on a trip", "to \\c[1]Daisy's Palace\\c[0]."])
	await _say("Luigi", ["Peach is going with us on the \\c[1]Vroom Shroom\\c[0]", "so we need to head over to her castle. \\|", "You know, the \\c[1]Mushroom Kingdom Castle\\c[0]?"])
	await _hero_jump()
	await _wait(0.2)
	await _say("Luigi", ["Good.\\.. Alright, let's go!\\.. Lock the door on", "the way out."])
	await _wait(0.2)

	# Luigi slips out through the wall and vanishes.
	await _luigi_step(Vector2i(-1, 0))
	_luigi.visible = false
	_se("mario_alrighty")
	await _wait(0.8)
	luigi_talk_done = true
	_event_active = false
	_refresh_lock()
	AccessibilityManager.announce("Luigi has left the room.")


func _inspect(text: String) -> void:
	_say_active = true
	_refresh_lock()
	await _say_text(NARRATOR_NAME, text, NARRATOR_COLOR)
	_say_active = false
	_refresh_lock()


func _flicker_lights() -> void:
	_se("switch1")
	AccessibilityManager.announce("The lights flicker.")
	if _flicker == null:
		return
	var tw := create_tween()
	tw.tween_property(_flicker, "color:a", 0.8, 0.3)
	tw.tween_callback(func() -> void: _se("switch1"))
	tw.tween_interval(0.8)
	tw.tween_property(_flicker, "color:a", 0.0, 0.3)


func _door_line(ex: Dictionary) -> void:
	_event_active = true
	_refresh_lock()
	if _luigi != null and _luigi.visible:
		await _hop(_luigi, HOP_HEIGHT, HOP_TIME)
	_se("luigi_8")
	await _say_text("Luigi", clean_text("Mario,\\. don't a forget breakfast!"), LUIGI_COLOR)
	_event_active = false
	_refresh_lock()
	_level._travel(ex)


# ---------------------------------------------------------------------------
# Dialogue helpers
# ---------------------------------------------------------------------------

## RM2k message text -> plain text: drops \c[n] colour codes, turns the \.
## pause into "." and the \| wait-for-key code into "...".
static func clean_text(text: String) -> String:
	var out := ""
	var i := 0
	while i < text.length():
		var ch := text[i]
		if ch == "\\" and i + 1 < text.length():
			var code := text[i + 1]
			if code == "c" and i + 2 < text.length() and text[i + 2] == "[":
				var close := text.find("]", i + 3)
				i = (close + 1) if close >= 0 else text.length()
				continue
			if code == ".":
				out += "."
				i += 2
				continue
			if code == "|":
				out += "..."
				i += 2
				continue
			i += 2
			continue
		out += ch
		i += 1
	return out


func _say(speaker: String, lines: Array) -> void:
	var text := ""
	for i in lines.size():
		if i > 0:
			text += "\n"
		text += clean_text(str(lines[i]))
	var color: Color = NARRATOR_COLOR
	if speaker == "Luigi":
		color = LUIGI_COLOR
	elif speaker == "Mario":
		color = MARIO_COLOR
	await _say_text(speaker, text, color)


func _say_text(speaker: String, text: String, color: Color) -> void:
	_say_active = true
	_refresh_lock()
	var seq: Array[Dictionary] = [{"name": speaker, "text": text, "name_color": color}]
	_dialogue.visible = true
	_dialogue.start_dialogue(seq)
	if fast_forward:
		await get_tree().create_timer(0.05).timeout
		_dialogue.call("_end_dialogue")
		await get_tree().process_frame
	else:
		await _dialogue.dialogue_finished
	_say_active = false
	_refresh_lock()


# ---------------------------------------------------------------------------
# Visual helpers
# ---------------------------------------------------------------------------

func _refresh_lock() -> void:
	_level._cutscene_locked = cutscene_running or _say_active or _event_active


func _wait(seconds: float) -> void:
	var t: float = 0.02 if fast_forward else seconds
	if t > 0.0:
		await get_tree().create_timer(t).timeout


func _se(sound: String, volume_db: float = 0.0) -> void:
	var path := OPENING_DIR + "sfx/" + sound + ".wav"
	if sound == "jump":
		path = JUMP_SFX
		volume_db += JUMP_SFX_BOOST_DB
	if not ResourceLoader.exists(path):
		return
	var player := AudioStreamPlayer.new()
	player.stream = load(path)
	player.volume_db = volume_db
	player.name = "SE_" + sound
	add_child(player)
	player.finished.connect(player.queue_free)
	player.play()


## The source events have the same voice sound twice in a row (two PlaySE
## commands). Play it once, with a short pause so the timing stays the same.
func _voice_line(sound: String) -> void:
	_se(sound)
	await _wait(0.12)


func _cell_pos(cell: Vector2i) -> Vector2:
	return Vector2(cell.x * TILE + TILE * 0.5, cell.y * TILE + TILE * 0.5)


func _dir_name(v: Vector2i) -> String:
	if v.x > 0:
		return "right"
	if v.x < 0:
		return "left"
	if v.y > 0:
		return "down"
	return "up"


func _build_flicker(ui: CanvasLayer) -> void:
	_flicker = ColorRect.new()
	_flicker.name = "LightFlicker"
	_flicker.color = Color(0, 0, 0, 0)
	_flicker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(_flicker)
	ui.move_child(_flicker, 0)
	_flicker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


# --- Hero ---------------------------------------------------------------

func _set_hero_charset(sheet: String, block: int) -> void:
	_hero_sheet = sheet
	_hero_block = block
	_level.set_charset_character(sheet, block)


func _hero_walk(steps: Array) -> void:
	var sprite: AnimatedSprite2D = _level._animated_sprite
	for step in steps:
		var dirv: Vector2i = step
		_level._facing_direction = _dir_name(dirv)
		var anim_name := "walk_%s" % _level._facing_direction
		if sprite.sprite_frames and sprite.sprite_frames.has_animation(anim_name):
			sprite.play(anim_name)
		var target: Vector2 = _level._player.position + Vector2(dirv.x * TILE, dirv.y * TILE)
		var t: float = 0.02 if fast_forward else WALK_TIME
		var tw := create_tween()
		tw.tween_property(_level._player, "position", target, t)
		await tw.finished
	var idle_name := "walk_%s" % _level._facing_direction
	if sprite.sprite_frames and sprite.sprite_frames.has_animation(idle_name):
		sprite.play(idle_name)
		sprite.stop()
		sprite.frame = 1


func _hop(node: CanvasItem, height: float, duration: float) -> void:
	var base_y: float = node.position.y
	var t: float = 0.04 if fast_forward else duration
	var tw := create_tween()
	tw.tween_property(node, "position:y", base_y - height, t * 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(node, "position:y", base_y, t * 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await tw.finished


## Common events 85 / 90 (animations 23 / 24): the hero is replaced by the
## mini Mario expression picture for a moment, then gets his sprite back.
func _hero_expression(kind: String) -> void:
	var sprite: AnimatedSprite2D = _level._animated_sprite
	if sprite != null:
		sprite.visible = false
	await _emote("hero", kind, 0.45)
	if sprite != null:
		sprite.visible = true


## Common event 86: hero jumps and shouts "Yah!".
func _hero_jump() -> void:
	_set_hero_charset(SHEET_MARIO, 2)
	_se("mlss_yah")
	_se("jump", -3.0)
	await _wait(0.05)
	await _hop(_level._player, HOP_HEIGHT, HOP_TIME)
	_set_hero_charset(SHEET_MARIO, 0)


# --- Luigi --------------------------------------------------------------

func _place_luigi(cell: Vector2i, dir: String, sheet: String, block: int) -> void:
	if _luigi == null:
		_luigi = AnimatedSprite2D.new()
		_luigi.name = "LuigiEvent"
		_luigi.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_level.add_child(_luigi)
	_luigi.visible = true
	_luigi.position = _cell_pos(cell)
	_luigi.scale = CHARSET_SCALE
	_luigi.offset = CHARSET_OFFSET
	_luigi_dir = dir
	_apply_luigi_charset(sheet, block)


func _apply_luigi_charset(sheet: String, block: int) -> void:
	_luigi.sprite_frames = _level.build_charset_frames(sheet, block)
	_luigi.visible = true
	_luigi_idle()


func _luigi_idle() -> void:
	var anim_name := "walk_%s" % _luigi_dir
	if _luigi.sprite_frames and _luigi.sprite_frames.has_animation(anim_name):
		_luigi.play(anim_name)
		_luigi.stop()
		_luigi.frame = 1


func _luigi_face(dir: String) -> void:
	_luigi_dir = dir
	if _luigi != null and _luigi.visible:
		_luigi_idle()


func _luigi_walk(steps: Array) -> void:
	for step in steps:
		await _luigi_step(step, false)
	_luigi_idle()


func _luigi_step(step: Vector2i, idle_after: bool = true) -> void:
	_luigi_dir = _dir_name(step)
	var anim_name := "walk_%s" % _luigi_dir
	if _luigi.sprite_frames and _luigi.sprite_frames.has_animation(anim_name):
		if _luigi.animation != anim_name or not _luigi.is_playing():
			_luigi.play(anim_name)
	var target: Vector2 = _luigi.position + Vector2(step.x * TILE, step.y * TILE)
	var t: float = 0.02 if fast_forward else WALK_TIME
	var tw := create_tween()
	tw.tween_property(_luigi, "position", target, t)
	await tw.finished
	if idle_after:
		_luigi_idle()


func _luigi_cell() -> Vector2i:
	if _luigi == null or not _luigi.visible:
		return Vector2i(-1, -1)
	return Vector2i(int(_luigi.position.x / TILE), int(_luigi.position.y / TILE))


# --- Emotes (RM2k animation cells shown above a character) ----------------

func _actor_pos(actor: String) -> Vector2:
	if actor == "hero":
		return _level._player.position
	return _luigi.position


func _icon(file_name: String, pos: Vector2, scale_factor: float) -> Sprite2D:
	var spr := Sprite2D.new()
	spr.texture = load(OPENING_DIR + file_name)
	spr.position = pos
	spr.scale = Vector2(scale_factor, scale_factor)
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_fx.add_child(spr)
	return spr


func _emote(actor: String, kind: String, duration: float) -> void:
	var base := _actor_pos(actor)
	if kind == "zzz":
		await _emote_zzz(base, duration)
	elif kind == "suspect" or kind == "argue":
		await _emote_expression(base, kind, duration)
	else:
		await _emote_bubble(base, kind, duration)


func _emote_bubble(base: Vector2, kind: String, duration: float) -> void:
	var bubble := _icon("emoticons/emote_bubble.png", base + Vector2(10, -62), EMOTE_SCALE)
	bubble.scale = Vector2.ZERO
	var icon_file := "emoticons/emote_question.png"
	if kind == "exclaim":
		icon_file = "emoticons/emote_exclaim.png"
	elif kind == "angry":
		icon_file = "emoticons/emote_angry.png"
	var icon := _icon(icon_file, base + Vector2(24, -60), EMOTE_SCALE)
	icon.modulate.a = 0.0
	if kind == "exclaim":
		_se("exclaim")
	elif kind == "ask":
		_se("confused")
	var pop: float = 0.02 if fast_forward else 0.12
	var hold: float = 0.02 if fast_forward else max(0.05, duration - pop - 0.18)
	var fade: float = 0.02 if fast_forward else 0.18
	var tw := create_tween()
	tw.tween_property(bubble, "scale", Vector2(EMOTE_SCALE, EMOTE_SCALE), pop).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(icon, "modulate:a", 1.0, pop * 0.6)
	tw.tween_interval(hold)
	tw.tween_property(bubble, "modulate:a", 0.0, fade)
	tw.parallel().tween_property(icon, "modulate:a", 0.0, fade)
	await tw.finished
	bubble.queue_free()
	icon.queue_free()


func _emote_zzz(base: Vector2, duration: float) -> void:
	var bubble := _icon("emoticons/emote_bubble.png", base + Vector2(10, -62), EMOTE_SCALE)
	var z1 := _icon("emoticons/emote_z.png", base + Vector2(-26, -80), EMOTE_SCALE)
	var z2 := _icon("emoticons/emote_z.png", base + Vector2(22, -98), EMOTE_SCALE)
	var z3 := _icon("emoticons/emote_z_big.png", base + Vector2(0, -118), EMOTE_SCALE)
	bubble.scale = Vector2.ZERO
	for z in [z1, z2, z3]:
		z.modulate.a = 0.0
	var pop: float = 0.02 if fast_forward else 0.12
	var fade: float = 0.02 if fast_forward else 0.18
	var step: float = 0.01 if fast_forward else max(0.05, (duration - pop - 0.3 - fade) / 3.0)
	var tw := create_tween()
	tw.tween_property(bubble, "scale", Vector2(EMOTE_SCALE, EMOTE_SCALE), pop).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(z1, "modulate:a", 1.0, 0.1)
	tw.tween_interval(step)
	tw.tween_property(z2, "modulate:a", 1.0, 0.1)
	tw.tween_interval(step)
	tw.tween_property(z3, "modulate:a", 1.0, 0.1)
	tw.tween_interval(step)
	tw.tween_property(bubble, "modulate:a", 0.0, fade)
	tw.parallel().tween_property(z1, "modulate:a", 0.0, fade)
	tw.parallel().tween_property(z2, "modulate:a", 0.0, fade)
	tw.parallel().tween_property(z3, "modulate:a", 0.0, fade)
	await tw.finished
	bubble.queue_free()
	z1.queue_free()
	z2.queue_free()
	z3.queue_free()


func _emote_expression(base: Vector2, kind: String, duration: float) -> void:
	var cells: Array = [12, 13, 14, 13] if kind == "suspect" else [9, 10, 11, 12, 13, 14]
	var icon := _icon("expressions/expr_%d.png" % int(cells[0]), base + CHARSET_OFFSET, CHARSET_SCALE.x)
	var frame_time: float = 0.02 if fast_forward else 0.06
	var total: float = 0.02 if fast_forward else duration
	var elapsed := 0.0
	var idx := 0
	while elapsed < total:
		icon.texture = load(OPENING_DIR + "expressions/expr_%d.png" % int(cells[idx % cells.size()]))
		idx += 1
		await get_tree().create_timer(frame_time).timeout
		elapsed += frame_time
	icon.queue_free()
