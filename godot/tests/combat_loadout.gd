extends SceneTree
var failures: Array[String] = []

func _initialize() -> void:
    call_deferred("_run")

func check(ok: bool, message: String) -> void:
    if not ok:
        failures.append(message)
        printerr(message)

func _run() -> void:
    root.get_node("Net").set_process(false)
    var script = load("res://scripts/survival/combat_loadout.gd")
    if script == null:
        check(false, "Faltou o limite de dois espaços de combate")
    else:
        var loadout = script.new()
        var bag := {"club": 1, "stone_axe": 1, "wood_shield": 1, "tactical_shield": 1, "stone": 12, "bow": 1}
        loadout.sync(bag)
        check(loadout.slots == ["club", "stone_axe"], "A mochila deve preencher apenas dois espaços com armas")
        check(loadout.assign(1, "wood_shield", bag), "Escudo deve poder ocupar o segundo espaço")
        check(loadout.slots == ["club", "wood_shield"] and loadout.shield() == "wood_shield", "Escudo precisa contar entre os dois espaços")
        check(loadout.assign(0, "tactical_shield", bag) and loadout.slots[1] == "", "Dois escudos não podem ocupar o mesmo braço")
        check(not loadout.assign(2, "stone_axe", bag), "Não pode haver terceiro espaço")
        check(not loadout.assign(1, "stone", bag), "Material não pode ocupar espaço de combate")
        check(not loadout.assign(1, "rifle", bag), "Arma não possuída não pode ser equipada")
        loadout.assign(1, "club", bag)
        loadout.clear_slot(1)
        loadout.sync(bag)
        check(loadout.slots[1] == "", "Guardar arma não pode equipá-la de novo na próxima atualização")
        loadout.assign(1, "bow", bag)
        bag.erase("tactical_shield")
        loadout.sync(bag)
        check(loadout.slots[0] == "" and loadout.shield() == "", "Perder ou largar escudo precisa tirá-lo do braço")
        loadout.assign(0, "bow", bag)
        check(loadout.slots[1] == "", "Mesmo arco não pode ocupar dois espaços")
    var player = load("res://scripts/player.gd").new()
    var controls = load("res://scripts/controls.gd")
    controls.reset()
    check(controls.binding("shield") == -MOUSE_BUTTON_RIGHT, "Defesa precisa usar botão direito por padrão")
    var config := ConfigFile.new()
    var migration_path := "user://combat_controls_%s.cfg" % OS.get_process_id()
    config.set_value("controls", "shield", -MOUSE_BUTTON_MIDDLE)
    config.save(migration_path)
    controls.load_and_apply(migration_path)
    check(controls.binding("shield") == -MOUSE_BUTTON_RIGHT, "Controle antigo de escudo precisa migrar para botão direito")
    config.set_value("controls", "fire", -MOUSE_BUTTON_RIGHT)
    config.set_value("controls", "aim", -MOUSE_BUTTON_XBUTTON1)
    config.save(migration_path)
    controls.load_and_apply(migration_path)
    check(controls.binding("shield") != controls.binding("fire") and controls.binding("fire") == -MOUSE_BUTTON_RIGHT, "Migrar defesa não pode atirar junto nem apagar o botão de tiro personalizado")
    config.set_value("controls", "shield", KEY_V)
    config.save(migration_path)
    controls.load_and_apply(migration_path)
    check(controls.binding("shield") == KEY_V, "Remapeamento personalizado não pode ser perdido")
    DirAccess.remove_absolute(ProjectSettings.globalize_path(migration_path))
    controls.reset()
    if not player.has_method("update_shield_guard"):
        check(false, "Faltou defesa enquanto o botão é mantido pressionado")
    else:
        var pointer = load("res://scripts/pointer_mode.gd")
        pointer._touch = 1 # captura em memória: headless não possui cursor nativo
        pointer.capture()
        player.set_shield("wood_shield")
        Input.action_press("shield")
        player.update_shield_guard()
        check(player.shield_raised, "Segurar defesa deve levantar a guarda")
        Input.action_release("shield")
        player.update_shield_guard()
        check(not player.shield_raised, "Soltar defesa deve abaixar a guarda")
        Input.action_press("shield")
        player.ui_blocking = func(): return true
        player.update_shield_guard()
        check(not player.shield_raised, "Inventário aberto não pode ativar defesa")
        player.ui_blocking = Callable()
        player.swimming = true
        player.update_shield_guard()
        check(not player.shield_raised, "Nadar precisa abaixar a guarda")
        player.swimming = false
        player.prone = true
        player.update_shield_guard()
        check(not player.shield_raised, "Deitar precisa abaixar a guarda")
        player.prone = false
        player.channel_left = 1.0
        player.update_shield_guard()
        check(not player.shield_raised, "Ação que ocupa as mãos precisa suspender a defesa")
        player.channel_left = 0.0
        player.set_shield("")
        player.update_shield_guard()
        check(not player.shield_raised, "Sem escudo não deve haver defesa")
        Input.action_release("shield")
        pointer.release()
        pointer._touch = -1
    player.free()
    print("COMBAT LOADOUT: ", "PASS" if failures.is_empty() else "FAIL", " (", failures.size(), " falhas)")
    quit(0 if failures.is_empty() else 1)
