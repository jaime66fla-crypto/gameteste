extends SceneTree
## Sem servidor: verifica o prazo real de abertura e o reabastecimento.
const Crate = preload("res://scripts/net/loot_crate.gd")
var failures: Array[String] = []

func _initialize() -> void:
    call_deferred("_run")

func _check(ok: bool, message: String) -> void:
    if not ok:
        failures.append(message)
        printerr(message)

func _crate(world: Node3D, id: String, extra: Dictionary = {}) -> Node3D:
    var crate := Crate.new()
    var data := {"id": id, "items": {"rifle": 60}}
    data.merge(extra, true)
    crate.setup(data)
    world.add_child(crate)
    return crate

func _run() -> void:
    var net := root.get_node("Net")
    net.set_process(false)
    net.set("session_token", "")
    net.set("profile", {})
    var world := Node3D.new()
    root.add_child(world)
    var closed := _crate(world, "closed")
    var supply := _crate(world, "supply")
    var dropped := _crate(world, "drop", {"drop": true, "name": "Teste"})
    var medical := _crate(world, "medical", {"med": true, "heal": 50})
    var early_refill := _crate(world, "early")
    var removed := _crate(world, "removed")
    await physics_frame
    for crate in [supply, dropped, medical, early_refill, removed]:
        crate.mark_opened()
    removed.queue_free() # sair da partida deve cancelar a limpeza sem erros.
    await create_timer(5.0).timeout
    supply.mark_opened() # evento repetido não deve recomeçar os dez segundos.
    early_refill.refill({"items": {"pistol": 30}})
    await create_timer(4.4).timeout
    for crate in [supply, dropped, medical]:
        _check(crate.visible, crate.name + ": desapareceu antes dos 10 segundos")
    await create_timer(0.9).timeout
    for crate in [supply, dropped, medical]:
        _check(crate.opened and not crate.visible, crate.name + ": caixa aberta não desapareceu após 10 segundos")
        _check(crate.collision_layer == 0, crate.name + ": caixa invisível continua bloqueando passagem e tiros")
        _check(is_instance_valid(crate), crate.name + ": o reabastecimento precisa manter a referência da caixa válida")
    _check(closed.visible and closed.collision_layer != 0, "Caixa fechada não pode desaparecer")
    _check(early_refill.visible and not early_refill.opened and early_refill.collision_layer != 0, "O prazo antigo escondeu uma caixa já reabastecida")
    supply.refill({"items": {"smg": 90}, "nades": 1})
    _check(supply.visible and not supply.opened and supply.collision_layer != 0, "Caixa reabastecida não reapareceu com colisão")
    _check(supply.collectible_glow.visible and supply.items.has("smg"), "Reabastecimento perdeu brilho ou novos itens")
    supply.mark_opened()
    await create_timer(9.4).timeout
    _check(supply.visible, "Segunda abertura não concedeu novamente os dez segundos")
    await create_timer(0.9).timeout
    _check(not supply.visible and supply.collision_layer == 0, "Segunda abertura não desapareceu após dez segundos")
    world.queue_free()
    await process_frame
    print("LOOT CRATE CLEANUP: ", "PASS" if failures.is_empty() else "FAIL", " (", failures.size(), " falhas)")
    quit(0 if failures.is_empty() else 1)
