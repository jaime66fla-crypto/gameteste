extends "res://scripts/ui/sharp_viewport.gd"
## Selected character, isolated from the world and intentionally unarmed.
const Registry = preload("res://scripts/characters/character_registry.gd")
var visual: Node3D
var character_id := ""
func _ready() -> void:
	super._ready()
	name = "InventoryCharacterPreview"
	custom_minimum_size = Vector2(92, 210)
	var world := Node3D.new()
	viewport.add_child(world)
	var environment := WorldEnvironment.new()
	var settings := Environment.new()
	viewport.transparent_bg = true
	settings.background_mode = Environment.BG_CLEAR_COLOR
	settings.background_color = Color(0.055, 0.057, 0.052)
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_color = Color("#d4d5ca")
	settings.ambient_light_energy = 0.75
	environment.environment = settings
	world.add_child(environment)
	for angle in [Vector3(-30, -25, 0), Vector3(-20, 145, 0)]:
		var light := DirectionalLight3D.new()
		light.rotation_degrees = angle
		light.light_energy = 1.4
		world.add_child(light)
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.position = Vector3(0, 1.02, -4.2)
	camera.fov = 30
	camera.look_at(Vector3(0, 0.9, 0))
	camera.current = true
	character_id = Registry.load_selection()
	visual = Registry.create_visual(character_id)
	if visual == null: return
	world.add_child(visual)
	if visual.has_method("vestir"): visual.call("vestir", Registry.load_outfit())
	if visual.has_method("set_armed"): visual.call("set_armed", false)
	visual.rotation.y = deg_to_rad(12)
	visual.call("animate", 1.0, 0.0, false, false, false, false, false)
func _process(delta: float) -> void:
	if is_visible_in_tree() and visual != null:
		visual.call("animate", delta, 0.0, false, false, false, false, false)
