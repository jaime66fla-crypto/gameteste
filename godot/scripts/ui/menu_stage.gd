extends "res://scripts/ui/sharp_viewport.gd"
## Palco exclusivo do hub: mesmo avatar, roupas, fuzil e postura do Cofre.
const Registry = preload("res://scripts/characters/character_registry.gd")
const Proportions = preload("res://scripts/weapons/WeaponProportions.gd")
const Catalog = preload("res://scripts/loja/store_catalog.gd")
const DRAG_SPEED := 0.008
var visual: Node3D
var character_id := ""
var yaw := deg_to_rad(22.0)
var dragging := false
var _pivot: Node3D
var _camera: Camera3D
var _rotation_area: Control

func _ready() -> void:
    super()
    var backdrop := TextureRect.new()
    backdrop.name = "HangarBackdrop"
    backdrop.texture = load("res://assets/ui/menu/hangar.png") as Texture2D
    backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
    backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
    backdrop.show_behind_parent = true
    add_child(backdrop)
    backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    viewport.transparent_bg = true
    viewport.msaa_3d = int(GameSettings.load_settings().get("msaa", 1))
    var world := Node3D.new()
    world.name = "Hangar"
    viewport.add_child(world)
    _build_environment(world)
    _build_ground_shadow(world)
    _camera = Camera3D.new()
    _camera.fov = 36.0
    world.add_child(_camera)
    _camera.look_at_from_position(Vector3(0, 1.04, -3.25), Vector3(0, 0.99, 0))
    _camera.current = true
    _pivot = Node3D.new()
    _pivot.name = "OperatorPivot"
    world.add_child(_pivot)
    character_id = Registry.load_selection()
    visual = Registry.create_visual(character_id)
    if visual == null:
        return
    visual.name = "MenuOperator"
    _pivot.add_child(visual)
    if visual.has_method("vestir"):
        visual.call("vestir", Registry.load_outfit())
    if visual.has_method("is_visual_ready") and not visual.call("is_visual_ready"):
        return
    _equip_rifle()
    visual.animate(1.0, 0.0, false, false, false, false, false)
    _pivot.rotation.y = yaw
    # Vignette sobre o render; mantém a UI separada e perfeitamente nítida.
    var shader := Shader.new()
    shader.code = """
shader_type canvas_item;
void fragment() {
    vec4 col = texture(TEXTURE, UV);
    float edge = smoothstep(0.1, 0.48, abs(UV.x - 0.5));
    float base = smoothstep(0.76, 1.0, UV.y);
    col.rgb *= 1.0 - edge * 0.68 - base * 0.2;
    COLOR = col;
}
"""
    var finish := ShaderMaterial.new()
    finish.shader = shader
    material = finish

func _fit() -> void:
    if not is_inside_tree() or size.x < 2.0 or size.y < 2.0:
        return
    # Não supersampla a tela inteira: resolução nativa, limitada a 1920px.
    var screen_scale := get_viewport().get_final_transform().get_scale().x
    var pixels := size * maxf(screen_scale, 1.0)
    pixels *= minf(1.0, 1920.0 / maxf(pixels.x, pixels.y))
    viewport.size = Vector2i(maxi(2, int(pixels.x)), maxi(2, int(pixels.y)))

func _equip_rifle() -> void:
    var mount := visual.get("weapon_mount") as Node3D
    var imported := Proportions.create_model("rifle", Catalog.texture_path(Registry.weapon_skin("rifle")))
    if mount == null or imported == null or not visual.has_method("bind_weapon"):
        if imported != null:
            imported.free()
        return
    var weapon := Node3D.new()
    weapon.name = "MenuWeapon"
    mount.add_child(weapon)
    weapon.add_child(imported)
    Proportions.apply(weapon, "rifle", imported)
    visual.configure_weapon("rifle", weapon.scale.x)
    visual.call("bind_weapon", weapon)
    visual.call("set_armed", true)
    visual.set("showcase_ready", true)

func handle_rotation_input(event: InputEvent, area: Control) -> void:
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
        _rotation_area = area
        dragging = event.pressed
        area.mouse_default_cursor_shape = Control.CURSOR_DRAG if dragging else Control.CURSOR_HSIZE
        if dragging:
            area.grab_focus()
        area.accept_event()
    elif event is InputEventMouseMotion and dragging:
        if not event.button_mask & MOUSE_BUTTON_MASK_LEFT:
            _end_drag()
            return
        yaw += event.relative.x * DRAG_SPEED
        area.accept_event()
    elif event is InputEventKey and event.pressed:
        if event.keycode in [KEY_LEFT, KEY_RIGHT]:
            yaw += 0.15 * (-1.0 if event.keycode == KEY_LEFT else 1.0)
            area.accept_event()
        elif event.keycode == KEY_HOME:
            yaw = deg_to_rad(22.0)
            area.accept_event()

func _input(event: InputEvent) -> void:
    # Soltar fora da área, sobre o chat ou sobre outro botão também encerra o giro.
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
        _end_drag()

func _end_drag() -> void:
    dragging = false
    if is_instance_valid(_rotation_area):
        _rotation_area.mouse_default_cursor_shape = Control.CURSOR_HSIZE

func _notification(what: int) -> void:
    if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
        _end_drag()

func _process(delta: float) -> void:
    if not is_visible_in_tree() or not is_instance_valid(visual):
        return
    _pivot.rotation.y = fposmod(yaw, TAU)
    visual.animate(minf(delta, 0.075), 0.0, false, false, false, false, false)

func _build_environment(world: Node3D) -> void:
    var environment := WorldEnvironment.new()
    var settings := Environment.new()
    settings.background_mode = Environment.BG_COLOR
    settings.background_color = Color(0, 0, 0, 0)
    settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    settings.ambient_light_color = Color("#b6c1ca")
    settings.ambient_light_energy = 0.55
    var sky_material := ProceduralSkyMaterial.new()
    sky_material.sky_top_color = Color("#a7b8c4")
    sky_material.sky_horizon_color = Color("#62564a")
    sky_material.ground_bottom_color = Color("#181b20")
    var sky := Sky.new()
    sky.sky_material = sky_material
    settings.sky = sky
    settings.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
    environment.environment = settings
    world.add_child(environment)
    for spec in [[Vector3(-32, -28, 0), Color("#ffe8ce"), 1.3], [Vector3(-20, 155, 0), Color("#ffa143"), 1.8], [Vector3(-25, 60, 0), Color("#b8cfe1"), 0.5]]:
        var light := DirectionalLight3D.new()
        light.rotation_degrees = spec[0]
        light.light_color = spec[1]
        light.light_energy = spec[2]
        world.add_child(light)

func _build_ground_shadow(world: Node3D) -> void:
    var shadow := MeshInstance3D.new()
    var plane := PlaneMesh.new()
    plane.size = Vector2(1.3, 0.8)
    shadow.mesh = plane
    var shader := Shader.new()
    shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
void fragment() {
    ALBEDO = vec3(0.0);
    ALPHA = (1.0 - smoothstep(0.1, 0.5, length(UV - 0.5))) * 0.55;
}
"""
    var surface := ShaderMaterial.new()
    surface.shader = shader
    shadow.material_override = surface
    shadow.position.y = 0.002
    world.add_child(shadow)
