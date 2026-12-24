extends Node

const SAVE_DIR := "user://saves/"
const SLOT_COUNT := 3
const SAVE_FILE := "save_%d.json"

var save_menu_mode: String = "new_game"

signal save_completed(slot: int)
signal load_completed(slot: int)


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)


func get_slot_info(slot: int) -> Dictionary:
	var path := _get_save_path(slot)
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var json := JSON.new()
	var err := json.parse(file.get_as_text())
	file.close()
	if err != OK:
		return {}
	return json.data


func save_game(slot: int, data: Dictionary) -> bool:
	var path := _get_save_path(slot)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	data["slot"] = slot
	data["timestamp"] = Time.get_datetime_string_from_system()
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	save_completed.emit(slot)
	return true


func load_game(slot: int) -> Dictionary:
	var data := get_slot_info(slot)
	if data.is_empty():
		return {}
	load_completed.emit(slot)
	return data


func delete_save(slot: int) -> bool:
	var path := _get_save_path(slot)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
		return true
	return false


func has_save(slot: int) -> bool:
	return FileAccess.file_exists(_get_save_path(slot))


func _get_save_path(slot: int) -> String:
	return SAVE_DIR + SAVE_FILE % slot
