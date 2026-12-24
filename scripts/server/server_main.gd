extends Node


func _ready() -> void:
	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args()
	var port := ServerCore.DEFAULT_PORT
	var port_str := ServerCore._cli_value(args, "port")
	if not port_str.is_empty():
		var p := port_str.to_int()
		if p >= 1 and p <= 65535:
			port = p
	print("[ServerMain] Dimensions Collide dedicated server")
	var core := ServerCore.new()
	core.name = "ServerCore"
	core.port = port
	add_child(core)
