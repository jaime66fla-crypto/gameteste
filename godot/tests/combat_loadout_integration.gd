extends SceneTree
const Controls = preload("res://scripts/controls.gd")
const Pointer = preload("res://scripts/pointer_mode.gd")
var failures: Array[String] = []

func _initialize() -> void:
    call_deferred("run")

func check(ok: bool, message: String) -> void:
    if not ok:
        failures.append(message)
        printerr(message)

func run() -> void:
    var Controller = load("res://scripts/survival/survival_controller.gd")
    var Inventory = load("res://scripts/survival/inventory_ui.gd")
    root.get_node("Net").set_process(false)
    root.get_node("Net").set("session_token", "")
    Controls.reset()
    var scene := Node3D.new()
    root.add_child(scene)
    var player = load("res://scripts/player.gd").new()
    scene.add_child(player)
    player.set_physics_process(false)
    player.start_unarmed()
    player.give_weapon("pistol", 30)
    player.give_weapon("rifle", 60)
    player.give_melee("club", "Clava")
    var ui = Inventory.new()
    root.add_child(ui)
    var controller = Controller.new() # sem _ready: sem mundo/rede
    controller.player = player
    controller.inventory = ui
    controller.inv = {"w_pistol": 1, "w_rifle": 1, "club": 1, "wood_shield": 1, "tactical_shield": 1}
    ui.set_inventory(controller.inv, 20, 60, "", "", "")
    ui.hide()
    ui.connect("combat_slot_requested", controller._on_combat_slot_requested)
    ui.connect("combat_slot_cleared", controller._on_combat_slot_cleared)
    player.combat_slot_handler = controller._select_combat_slot
    controller.combat_loadout.sync(controller.inv)
    controller._apply_combat_loadout()
    ui.combat_slot_requested.emit(1, "wood_shield")
    check(player.shield_id == "wood_shield" and ui.combat_slots == ["w_pistol", "wood_shield"], "Escudo deve ocupar um dos dois espaços e aparecer no braço")
    check(player.slot_order == ["pistol"] and player.combat_allowed_weapons == ["pistol"], "Fuzil guardado não pode entrar nos atalhos de combate")
    ui.combat_slot_requested.emit(0, "club")
    check(player.melee_weapon == "club" and player.shield_id == "wood_shield", "Arma branca deve funcionar com escudo")
    var holster := InputEventAction.new()
    holster.action = "holster"
    holster.pressed = true
    player._unhandled_input(holster)
    check(player.weapon_holstered and player.melee_weapon.is_empty(), "H com clava e escudo não pode sacar pistola que só está na mochila")
    ui.combat_slot_requested.emit(0, "club")
    ui.combat_slot_requested.emit(0, "w_rifle")
    check(player.current_weapon == "rifle" and player.melee_weapon.is_empty() and player.shield_id == "wood_shield", "Trocar arma com escudo não pode deixar duas armas na mão")
    ui.combat_slot_cleared.emit(1)
    check(player.shield_id.is_empty() and ui.shield_on.is_empty(), "Guardar escudo deve atualizar modelo e inventário")
    ui.combat_slot_requested.emit(1, "w_pistol")
    Pointer._touch = 1
    Pointer.capture()
    var event := InputEventAction.new()
    event.action = "weapon_2"
    event.pressed = true
    player._unhandled_input(event)
    check(player.current_weapon == "pistol", "Tecla 2 deve sacar a arma do espaço 2")
    event.action = "weapon_3"
    player._unhandled_input(event)
    check(player.current_weapon == "pistol", "Tecla 3 não pode ultrapassar dois espaços")
    controller.set_shield("tactical_shield") # antigo botão de usar também respeita o limite
    check(player.shield_id == "tactical_shield" and ui.combat_slots == ["w_rifle", "tactical_shield"], "Atalho antigo de escudo não pode criar terceiro equipamento")
    controller.inv["bow"] = 1
    player.give_weapon("bow", 0)
    controller.combat_loadout.sync(controller.inv)
    ui.combat_slot_requested.emit(0, "bow")
    check(player.has_bow(), "Arco equipado precisa ocupar o espaço da arma")
    Input.action_press("shield")
    player.update_shield_guard()
    check(not player.has_bow() and player.shield_raised, "Defesa com arco precisa liberar as mãos antes de levantar o escudo")
    Input.action_release("shield")
    player.update_shield_guard()
    controller.inv["wood_spear"] = 1
    player.give_melee("wood_spear", "Lança de madeira")
    controller.combat_loadout.sync(controller.inv)
    ui.combat_slot_requested.emit(0, "wood_spear")
    Input.action_press("shield")
    player.update_shield_guard()
    check(player.melee_weapon.is_empty() and player.shield_raised, "Defender com lança deve liberar a mão esquerda antes de levantar o escudo")
    Input.action_release("shield")
    player.update_shield_guard()
    ui.combat_slot_requested.emit(0, "w_rifle")
    controller.inv.erase("tactical_shield")
    controller.combat_loadout.sync(controller.inv)
    controller._apply_combat_loadout()
    check(player.shield_id.is_empty(), "Largar o escudo deve tirá-lo do braço")
    ui.combat_slot_cleared.emit(0)
    check(player.weapon_holstered and player.combat_allowed_weapons.is_empty(), "Sem espaços equipados a arma precisa ficar guardada")
    event.action = "holster"
    player._unhandled_input(event)
    check(player.weapon_holstered, "H não pode sacar arma que só está na mochila")
    Pointer.release()
    Pointer._touch = -1
    player.combat_slot_handler = Callable()
    controller.free()
    ui.queue_free()
    scene.queue_free()
    await process_frame
    print("COMBAT INTEGRATION: ", "PASS" if failures.is_empty() else "FAIL", " (", failures.size(), " falhas)")
    quit(0 if failures.is_empty() else 1)
