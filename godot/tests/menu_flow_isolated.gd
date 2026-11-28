extends "res://tests/menu_flow.gd"
## Executa o contrato existente de navegação, com Net inteiramente em memória.
## A fixture substitui HTTP e polling; nunca renova nem transmite a sessão salva.
const Fixture = preload("res://tests/menu_showcase.gd")

func _initialize() -> void:
    call_deferred("_prepare_isolated")

func _prepare_isolated() -> void:
    var net := root.get_node("Net")
    net.set_script(Fixture.OfflineMenuNet)
    net.set("session_token", "")
    net.set("profile", {})
    net.set_process(false)
    _run()
