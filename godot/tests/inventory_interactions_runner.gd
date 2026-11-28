extends SceneTree
class OfflineNet:
	extends "res://scripts/net/net.gd"
	func _process(_delta: float) -> void: pass
	func _api(_path: String, _body: Dictionary = {}, _method: int = HTTPClient.METHOD_POST) -> Dictionary:
		return {"status": 503, "data": {}}
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var net := root.get_node("Net")
	net.set_script(OfflineNet)
	net.set_process(false)
	net.set("session_token", "")
	net.set("profile", {})
	var scene: Node = load("res://tests/inventory_interactions.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
