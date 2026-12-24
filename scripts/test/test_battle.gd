extends Node2D

@onready var _back_label: Label = $UILayer/Label

func _ready() -> void:
	pass


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_ESCAPE:
			get_tree().change_scene_to_file("res://scenes/ui/season_select.tscn")
