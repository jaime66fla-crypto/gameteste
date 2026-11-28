extends SceneTree
## Menu real: sessão de teste apenas em memória, seleção isolada, sem compras.
var failures: Array[String] = []

class OfflineMenuNet:
    extends "res://scripts/net/net.gd"
    func _process(_delta: float) -> void:
        pass
    func _api(_path: String, _body: Dictionary = {}, _method: int = HTTPClient.METHOD_POST) -> Dictionary:
        return {"status": 503, "data": {"error": "Teste isolado, sem rede."}}
    func fetch_leaderboard(_limit: int = 10) -> Dictionary:
        return {"players": [{"position": 1, "name": "pato222playtest", "xp": 59060}, {"position": 2, "name": "leo", "xp": 14560}, {"position": 3, "name": "Jaimexzz.dev", "xp": 8044}], "me": {"position": 3, "name": "Jaimexzz.dev", "xp": 8044}}

func _initialize() -> void:
    call_deferred("_run")

func _check(ok: bool, message: String) -> void:
    if not ok:
        failures.append(message)
        printerr(message)

func _frames(count: int = 5) -> void:
    for i in count:
        await process_frame

func _mouse(at: Vector2, pressed: bool) -> void:
    var event := InputEventMouseButton.new()
    event.position = at
    event.button_index = MOUSE_BUTTON_LEFT
    event.pressed = pressed
    root.push_input(event, true)

func _motion(at: Vector2, relative: Vector2) -> void:
    var event := InputEventMouseMotion.new()
    event.position = at
    event.relative = relative
    event.button_mask = MOUSE_BUTTON_MASK_LEFT
    root.push_input(event, true)

func _run() -> void:
    var net := root.get_node("Net")
    net.set_script(OfflineMenuNet)
    net.set_process(false)
    net.set("session_token", "") # _ready abre login sem HTTP/salvamento.
    net.set("profile", {})
    var registry = load("res://scripts/characters/character_registry.gd")
    registry.storage_path = "user://menu_showcase_%s.cfg" % OS.get_process_id()
    var menu: Control = load("res://scenes/menu.tscn").instantiate()
    root.add_child(menu)
    current_scene = menu
    menu.set("_suppress_ui_save", true)
    net.set("session_token", "menu-showcase-test")
    net.set("profile", {"name": "Jaimexzz.dev", "rank": "Aspirante", "xp": 8044, "rankXp": 7200, "nextRankXp": 8500, "nextRank": "2º Tenente", "kills": 16, "botKills": 149, "wins": 22, "matches": 104, "brasas": 164, "owned": []})
    menu.set("leaderboard_cache", {"players": [{"position": 1, "name": "pato222playtest", "xp": 59060}, {"position": 2, "name": "leo", "xp": 14560}, {"position": 3, "name": "Jaimexzz.dev", "xp": 8044}], "me": {"position": 3, "name": "Jaimexzz.dev", "xp": 8044}})
    menu.call("_show_main")
    await _frames(10)
    for button in ["MultiplayerButton", "StartButton", "FriendsButton", "CharactersButton", "StoreButton", "ConfigButton", "LogoutButton", "ExitButton", "BuyBrasasButton", "EditProfileButton", "FooterTermsButton"]:
        _check(menu.find_child(button, true, false) is BaseButton, "Ação do menu faltando: " + button)
    var stage := menu.find_child("MenuStage", true, false)
    _check(stage != null, "Palco 3D do menu faltando")
    if stage != null:
        var visual: Node3D = stage.get("visual")
        _check(visual != null and visual.get("ready_ok"), "Personagem selecionado não carregou")
        _check(stage.get("character_id") == registry.load_selection(), "Menu usa personagem diferente do Cofre")
        _check(stage.find_child("MenuWeapon", true, false) != null, "Arma não está na mão do personagem")
        _check(visual != null and visual.get("armed") and visual.get("showcase_ready"), "Personagem não está em postura tática animada")
        if visual != null:
            var player: AnimationPlayer = visual.get("animation_player")
            _check(player != null and not str(visual.get("current_clip")).is_empty(), "Animação do personagem não iniciou")
            var before: float = player.current_animation_position
            await create_timer(0.15).timeout
            _check(not is_equal_approx(before, player.current_animation_position), "Animação ficou congelada")
        var drag := menu.find_child("CharacterRotateArea", true, false) as Control
        _check(drag != null, "Região de rotação faltando")
        if drag != null:
            var at := drag.get_global_rect().get_center()
            var yaw: float = stage.get("yaw")
            _mouse(at, true)
            for i in 16:
                _motion(at, Vector2(100, 0))
            _mouse(at, false)
            await _frames()
            var rotation: float = stage.get("yaw")
            _check(absf(rotation - yaw) > TAU, "Arrasto não permite giro contínuo de 360 graus")
            _motion(at, Vector2(100, 0))
            _check(is_equal_approx(rotation, stage.get("yaw")), "Giro continuou após soltar o mouse")
            _mouse(at, true)
            _mouse(Vector2(1, 1), false)
            _motion(at, Vector2(100, 0))
            _check(is_equal_approx(rotation, stage.get("yaw")), "Soltar fora da área não interrompeu o giro")
            _check(drag.mouse_default_cursor_shape == Control.CURSOR_HSIZE, "Cursor de arrasto não voltou ao normal após soltar fora da área")
    var ladder := menu.find_child("RankLadder", true, false) as Control
    var rank_button := menu.find_child("RankLadderToggle", true, false) as Button
    _check(ladder != null and not ladder.visible, "Menu deveria começar com patentes recolhidas")
    rank_button.pressed.emit()
    _check(ladder.visible, "Lista de patentes deixou de abrir")
    rank_button.pressed.emit()
    var more := menu.find_child("ExpandLeaderboardButton", true, false) as Button
    _check(more != null, "Faltou acesso ao ranking completo")
    more.pressed.emit()
    await _frames()
    _check(menu.get("leaderboard_rows") == 10, "Ranking completo não abriu")
    (menu.find_child("ExpandLeaderboardButton", true, false) as Button).pressed.emit()
    await _frames()
    # Trocar a seleção deve trocar o modelo real do menu, mantendo arma e animação.
    var available: Array = registry.owned_characters()
    if available.size() > 1:
        _check(registry.select_character(available[1].id) == OK, "Seleção isolada de teste falhou")
        menu.call("_show_main")
        await _frames()
        var selected_stage := menu.find_child("MenuStage", true, false)
        _check(selected_stage.get("character_id") == available[1].id, "Menu não acompanhou a seleção do Cofre")
        _check(selected_stage.find_child("MenuWeapon", true, false) != null, "Segundo personagem ficou sem arma")
        registry.select_character(registry.DEFAULT_ID)
        menu.call("_show_main")
        await _frames()
    for dimensions in [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1024, 768), Vector2i(960, 720), Vector2i(1920, 1080)]:
        root.size = dimensions
        await _frames(8)
        for button in ["MultiplayerButton", "ConfigButton", "ExitButton"]:
            var control := menu.find_child(button, true, false) as Control
            var rect := control.get_global_rect()
            _check(rect.end.x <= menu.size.x + 1.0 and rect.end.y <= menu.size.y + 1.0, "%s fora da tela em %s" % [button, dimensions])
    root.size = Vector2i(1600, 900)
    await _frames(8)
    # Volta à apresentação de frente depois do teste de rotação.
    (menu.find_child("MenuStage", true, false)).set("yaw", deg_to_rad(22.0))
    # O screenshot vem do jogo renderizado, nunca de uma imagem do conceito.
    for argument in OS.get_cmdline_user_args():
        if argument.begins_with("shot=") and DisplayServer.get_name() != "headless":
            await create_timer(0.5).timeout
            await RenderingServer.frame_post_draw
            root.get_texture().get_image().save_png(argument.trim_prefix("shot="))
    var config := menu.find_child("ConfigButton", true, false) as Button
    var config_at := config.get_global_rect().get_center()
    _mouse(config_at, true)
    _mouse(config_at, false)
    await _frames()
    _check(menu.find_child("SensitivitySlider", true, false) != null, "Configurações deixaram de abrir")
    _check(menu.find_child("MenuStage", true, false) == null, "Palco 3D não foi liberado ao sair do menu")
    var back := menu.find_child("BackButton", true, false) as Button
    back.pressed.emit()
    await _frames()
    _check(menu.find_child("MenuStage", true, false) != null, "Personagem não voltou com o menu")
    root.content_scale_size = Vector2i(960, 720)
    root.size = Vector2i(960, 720)
    await _frames(10)
    var compact_drag := menu.find_child("CharacterRotateArea", true, false) as Control
    var compact_stage := menu.find_child("MenuStage", true, false) as Control
    _check(menu.get("hub_compact"), "Layout de janela estreita não ativou")
    _check(compact_stage != null and compact_drag != null and compact_stage.get_parent() == compact_drag, "Prévia não entrou no fluxo do menu compacto")
    var hub_scroll := menu.find_child("HubScroll", true, false) as ScrollContainer
    _check(hub_scroll.get_v_scroll_bar().max_value > hub_scroll.size.y, "Janela estreita precisa de rolagem para acessar todos os botões")
    menu.queue_free()
    await _frames()
    net.set("session_token", "")
    net.set("profile", {})
    DirAccess.remove_absolute(ProjectSettings.globalize_path(registry.storage_path))
    print("MENU SHOWCASE: ", "PASS" if failures.is_empty() else "FAIL", " (", failures.size(), " falhas)")
    quit(0 if failures.is_empty() else 1)
