extends Node
## Room server for Nitro Rivals. PORT = WebSocket port (default 47780). UDP=1 also opens the ENet port 47777.
func _ready() -> void:
	Engine.max_fps = 60
	var port := int(OS.get_environment("PORT")) if OS.get_environment("PORT") != "" else ServerCore.WS_PORT
	var s := ServerCore.new()
	add_child(s)
	var err := s.start(ServerCore.PORT, port, OS.get_environment("UDP") == "1")
	print("Nitro Rivals server: WebSocket %d -> %s" % [port, error_string(err)])
	if err != OK: get_tree().quit(1)
	for i in Maps.LIST.size(): s.want_track(i)
	if OS.get_environment("DNF") != "": s.dnf = int(OS.get_environment("DNF")) # local tests only
