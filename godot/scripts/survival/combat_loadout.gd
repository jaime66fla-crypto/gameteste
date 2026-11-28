extends RefCounted
## Dois espaços locais de combate. Posse e quantidades continuam no servidor.
const Data = preload("res://scripts/survival/survival_data.gd")
var slots: Array[String] = ["", ""]
var _seen: Dictionary = {}

static func accepts(item: String, inventory: Dictionary) -> bool:
    var entry := Data.item(item)
    return int(inventory.get(item, 0)) > 0 and not bool(entry.get("soon", false)) and (entry.has("weapon") or entry.has("melee") or entry.has("shield"))

func assign(index: int, item: String, inventory: Dictionary) -> bool:
    if index < 0 or index >= 2 or not accepts(item, inventory):
        return false
    # Uma única unidade equipada; escudos alternativos também compartilham o braço.
    for other in 2:
        if other != index and (slots[other] == item or (Data.item(item).has("shield") and Data.item(slots[other]).has("shield"))):
            slots[other] = ""
    slots[index] = item
    return true

func clear_slot(index: int) -> void:
    if index >= 0 and index < 2:
        slots[index] = ""

func shield() -> String:
    for item in slots:
        if Data.item(item).has("shield"):
            return item
    return ""

func sync(inventory: Dictionary) -> void:
    for index in 2:
        if not slots[index].is_empty() and not accepts(slots[index], inventory):
            slots[index] = ""
    # Saque novo preenche espaços vazios; itens guardados não voltam sozinhos.
    for item in inventory:
        var id := str(item)
        if not accepts(id, inventory) or Data.item(id).has("shield") or int(_seen.get(id, 0)) > 0 or id in slots:
            continue
        var empty := slots.find("")
        if empty >= 0:
            slots[empty] = id
    _seen = inventory.duplicate()

func reset() -> void:
    slots.assign(["", ""])
    _seen.clear()
