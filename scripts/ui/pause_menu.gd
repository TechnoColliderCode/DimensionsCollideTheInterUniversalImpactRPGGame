extends Control

signal closed

const COMMANDS: Array[String] = ["Item", "Skill", "Equip", "Status", "Row", "Wait", "Quit"]

const PARTY: Array[Dictionary] = [
	{
		"name": "Mario", "hp": 120, "max_hp": 120, "mp": 30, "max_mp": 30,
		"face": "res://assets/sprites/characters/mario/overworld/face/Actor1 (2).png",
	},
	{
		"name": "Luigi", "hp": 100, "max_hp": 100, "mp": 40, "max_mp": 40,
		"face": "res://assets/sprites/characters/luigi/overworld/face/Actor1 (2).png",
	},
	{
		"name": "Sonic", "hp": 90, "max_hp": 90, "mp": 20, "max_mp": 20,
		"face": "res://assets/sprites/characters/sonic/overworld/idle/Sonic Idle Template.png",
		"cell": Vector2(34, 35),
	},
]

const TEXT_COLOR := Color(0.72, 0.8, 0.93)
const SELECT_BG := Color(0.95, 0.66, 0.23)

@onready var _command_list: VBoxContainer = %CommandList
@onready var _info_label: Label = %InfoLabel
@onready var _zenny_label: Label = %ZennyLabel
@onready var _status_list: VBoxContainer = %StatusList

var _selected: int = 0
var _rows: Array[PanelContainer] = []
var _row_labels: Array[Label] = []
var _row_arrows: Array[Label] = []
var _font_regs: Array[Dictionary] = []
var _normal_style: StyleBoxFlat
var _select_style: StyleBoxFlat


func _ready() -> void:
	_normal_style = StyleBoxFlat.new()
	_normal_style.bg_color = Color(0, 0, 0, 0)
	_normal_style.content_margin_left = 10.0
	_normal_style.content_margin_right = 10.0
	_normal_style.content_margin_top = 7.0
	_normal_style.content_margin_bottom = 7.0

	_select_style = StyleBoxFlat.new()
	_select_style.bg_color = SELECT_BG
	_select_style.content_margin_left = 10.0
	_select_style.content_margin_right = 10.0
	_select_style.content_margin_top = 7.0
	_select_style.content_margin_bottom = 7.0

	_font_regs.append({"label": _zenny_label, "base": 20})
	_font_regs.append({"label": _info_label, "base": 18})

	_build_commands()
	_build_status()
	_apply_fonts()
	AccessibilityManager.setting_changed.connect(_on_accessibility_changed)
	_update_selection()


func _build_commands() -> void:
	for i in COMMANDS.size():
		var row := PanelContainer.new()
		var hbox := HBoxContainer.new()
		var label := Label.new()
		label.text = COMMANDS[i]
		hbox.add_child(label)
		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hbox.add_child(spacer)
		var arrow := Label.new()
		arrow.text = ">"
		hbox.add_child(arrow)
		row.add_child(hbox)
		_command_list.add_child(row)
		_rows.append(row)
		_row_labels.append(label)
		_row_arrows.append(arrow)
		_font_regs.append({"label": label, "base": 22})
		_font_regs.append({"label": arrow, "base": 22})


func _build_status() -> void:
	for member in PARTY:
		var block := HBoxContainer.new()
		block.add_theme_constant_override("separation", 16)

		var face := TextureRect.new()
		var sheet: Texture2D = load(member["face"])
		if sheet != null:
			if member.has("cell"):
				var atlas := AtlasTexture.new()
				atlas.atlas = sheet
				atlas.region = Rect2(Vector2.ZERO, member["cell"])
				face.texture = atlas
			else:
				face.texture = sheet
		face.custom_minimum_size = Vector2(88, 88)
		face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		face.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		block.add_child(face)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 6)
		block.add_child(info)

		var name_label := Label.new()
		name_label.text = member["name"]
		name_label.add_theme_color_override("font_color", Color.WHITE)
		info.add_child(name_label)
		_font_regs.append({"label": name_label, "base": 24})

		var line2 := HBoxContainer.new()
		line2.add_theme_constant_override("separation", 30)
		info.add_child(line2)
		_add_line(line2, "L 1", 20)
		_add_line(line2, "Normal", 20)
		_add_line(line2, "H %d/ %d" % [member["hp"], member["max_hp"]], 20)

		var line3 := HBoxContainer.new()
		line3.add_theme_constant_override("separation", 30)
		info.add_child(line3)
		var indent := Label.new()
		indent.custom_minimum_size = Vector2(64, 0)
		line3.add_child(indent)
		_add_line(line3, "M %d/ %d" % [member["mp"], member["max_mp"]], 20)

		_status_list.add_child(block)


func _add_line(parent: Node, text: String, base: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", Color(0.84, 0.9, 0.98))
	parent.add_child(label)
	_font_regs.append({"label": label, "base": base})
	return label


func _apply_fonts() -> void:
	for reg in _font_regs:
		var label: Label = reg["label"]
		label.add_theme_font_size_override("font_size", AccessibilityManager.get_effective_font_size(reg["base"]))


func _on_accessibility_changed(_setting: String, _value: Variant) -> void:
	_apply_fonts()


func _update_selection() -> void:
	for i in _rows.size():
		if i == _selected:
			_rows[i].add_theme_stylebox_override("panel", _select_style)
			_row_labels[i].add_theme_color_override("font_color", Color.BLACK)
			_row_arrows[i].visible = true
		else:
			_rows[i].add_theme_stylebox_override("panel", _normal_style)
			_row_labels[i].add_theme_color_override("font_color", TEXT_COLOR)
			_row_arrows[i].visible = false


func _move_selection(dir: int) -> void:
	_selected = wrapi(_selected + dir, 0, COMMANDS.size())
	SFX.play_cursor()
	_update_selection()


func _activate() -> void:
	match COMMANDS[_selected]:
		"Quit":
			SFX.play_ok()
			get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")
		_:
			SFX.play_buzzer()
			_info_label.text = ""


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_up"):
		_move_selection(-1)
		accept_event()
	elif event.is_action_pressed("ui_down"):
		_move_selection(1)
		accept_event()
	elif event.is_action_pressed("ui_accept"):
		_activate()
		accept_event()
	elif event.is_action_pressed("cancel"):
		SFX.play_cancel()
		_close()
		accept_event()


func _close() -> void:
	closed.emit()
	queue_free()
