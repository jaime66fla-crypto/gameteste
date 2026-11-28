extends SceneTree
var failures := 0
class OfflineNet:
	extends "res://scripts/net/net.gd"
	func _process(_delta: float) -> void: pass
	func _api(_path: String, _body: Dictionary = {}, _method: int = HTTPClient.METHOD_POST) -> Dictionary:
		return {"status": 503, "data": {}}
func _initialize() -> void: call_deferred("run")
func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", message)
func run() -> void:
	var net := root.get_node("Net")
	net.set_script(OfflineNet)
	net.set_process(false)
	net.set("session_token", "")
	net.set("profile", {})
	root.size = Vector2i(1600, 900)
	var ui = load("res://scripts/survival/inventory_ui.gd").new()
	root.add_child(ui)
	ui._layout.slots = []
	ui.set_inventory({"wood": 20, "stone": 10, "fiber": 21, "stick": 21, "rope": 2, "stone_axe": 1, "berries": 5}, 22.3, 60.0)
	ui.open()
	ui._layout.move_stack(0, 8, 3)
	var indices: Array = ui.bag_visible_indices("madeira")
	check(indices.size() == 2 and indices.has(0) and indices.has(8), "search preserves split-stack source indices")
	check(ui.bag_visible_indices("nonexistent").is_empty(), "search has an empty result")
	var before: Array = ui._layout.slots.duplicate(true)
	ui.bag_visible_indices("", 1)
	check(ui._layout.slots == before, "view sorting never changes saved slot layout")
	var recipes: Array = ui.SurvivalData.recipes()
	var recipe: Dictionary = {}
	for candidate in recipes:
		if not candidate.get("soon", false) and not candidate.get("page", false):
			recipe = candidate
			break
	check(ui.recipe_matches(recipe, str(recipe.name)), "recipe search matches name")
	check(not ui.recipe_matches(recipe, "nonexistent"), "recipe search excludes unmatched names")
	var emitted: Array = []
	ui.combat_slot_requested.connect(func(index, item): emitted.append([index, item]))
	ui._selected = "stone_axe"
	ui._refresh_detail()
	await process_frame
	var equip: Button = ui.find_child("EquipCombat1", true, false)
	check(equip != null, "combat item exposes explicit slot action")
	if equip != null: equip.pressed.emit()
	check(emitted == [[0, "stone_axe"]], "equip action emits intent without changing inventory")
	check(ui.inv.get("stone_axe") == 1, "equip intent preserves authoritative inventory")
	emitted.clear()
	ui._primary("stone_axe")
	check(emitted == [[0, "stone_axe"]], "double click equips the first free combat slot")
	emitted.clear()
	ui.combat_slots = ["bow", "wood_shield"]
	ui._primary("stone_axe")
	check(emitted.is_empty() and ui._selected == "stone_axe", "full loadout requires an explicit replacement action")
	ui.combat_slots = ["stone_axe", "wood_shield"]
	ui._refresh_left()
	ui.set_status(100, 60, 48, "Machado de pedra")
	ui._selected_recipe = "stone_axe"
	ui._refresh_side()
	ui._refresh_grid()
	var crafts: Array = []
	ui.craft_requested.connect(func(id): crafts.append(id))
	var craft: Button = ui.find_child("CraftSelectedRecipe", true, false)
	check(craft != null and not craft.disabled, "ready selected recipe can be crafted")
	var inventory_before: Dictionary = ui.inv.duplicate()
	if craft != null: craft.pressed.emit()
	check(crafts == ["stone_axe"] and ui.inv == inventory_before, "craft sends exactly one request without consuming local materials")
	ui._only_ready = true
	var impossible := {"id": "test", "name": "Test", "needs": {"wood": 99999}, "gives": ["wood", 1]}
	check(not ui.recipe_matches(impossible), "available-only filter uses authoritative recipe requirements")
	ui._only_ready = false
	ui._filter = 2
	check(not ui.recipe_matches(recipe), "category filter excludes other categories")
	ui._filter = 0
	for dimensions in [Vector2i(1280, 720), Vector2i(960, 720), Vector2i(1920, 1080)]:
		root.content_scale_size = dimensions
		root.size = dimensions
		ui._fit()
		for frame in 8: await process_frame
		var bounds: Rect2 = ui._panel.get_global_rect()
		check(bounds.position.x >= 0 and bounds.position.y >= 0 and bounds.end.x <= dimensions.x + 1 and bounds.end.y <= dimensions.y + 1, "panel fits %s: %s" % [dimensions, bounds])
	root.content_scale_size = Vector2i(1280, 720)
	root.size = Vector2i(1600, 900)
	ui._fit()
	for frame in 15: await process_frame
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("shot=") and DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(argument.trim_prefix("shot="))
	ui.free()
	print("INVENTORY REDESIGN: ", "PASS" if failures == 0 else "FAIL", " (", failures, ")")
	quit(0 if failures == 0 else 1)

