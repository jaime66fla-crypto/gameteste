extends Node3D
## F6: jab esquerdo → direto direito → guarda, em um ciclo de 1,20 s.
## Clipes locais à demonstração: não altera o avatar ou o combate do jogo.
## 1/2: modo de dano; 3: câmera lenta; espaço: pausa; ←/→: câmera;
## ↑/↓: distância. --capture=<pasta> salva poses em tempos exatos.
const Stage = preload("res://scripts/previews/preview_stage.gd")
const HitboxScript = preload("res://scripts/net/hitbox.gd")
const DummyScript = preload("res://scripts/training_dummy.gd")
const SoundFXScript = preload("res://scripts/sound_fx.gd")
const PUNCH_REACH := 2.2
const MODES := {"combate": {"name": "Combate", "damage": 15.0}, "sobrevivencia": {"name": "Sobrevivência", "damage": 12.0}}
const CYCLE := 1.2
const JAB_END := 0.56
const SAMPLE_FPS := 60
# Acelera a extensão e comprime a sustentação longa dos clipes originais;
# conserva tempo para recolher a mão antes do próximo golpe.
const JAB_TIMES := [0.0, 0.12, 0.20, 0.25, 0.46, 0.56]
const JAB_SOURCE := [0.0, 0.133333, 0.20, 0.40, 0.733333, 0.866667]
const CROSS_TIMES := [0.0, 0.12, 0.24, 0.29, 0.53, 0.64]
const CROSS_SOURCE := [0.0, 0.166667, 0.30, 0.533333, 0.85, 1.0]
# Som na aceleração; dano na extensão, uma vez por mão e por ciclo.
const EVENTS := [[0.12, "Left", false], [0.20, "Left", true], [0.68, "Right", false], [0.80, "Right", true]]

var avatar: Node3D
var camera: Camera3D
var dummy: Node3D
var sound: Node
var hint: Label
var mode := "combate"
var distance := 0.78
var _orbit := 0.85
var _paused := false
var _slow := false
var _started := false
var _elapsed := 0.0
var _event_index := 0
var _active_hand := "Left"
var last_result := ""
var hits := 0

func _ready() -> void:
	camera = Stage.build(self)
	avatar = load("res://scenes/characters/atacante.tscn").instantiate()
	add_child(avatar)
	dummy = DummyScript.new()
	add_child(dummy)
	dummy.rotation.y = PI
	sound = SoundFXScript.new()
	sound.set("spatial_audio", false)
	add_child(sound)
	hint = Stage.hint(self, "")
	await get_tree().process_frame
	avatar.call("set_armed", false)
	# Os letreiros de treino cobriam as poses; o resultado fica na legenda fixa.
	(dummy.get("board") as Label3D).visible = false
	var actor := dummy.get("actor") as Node3D
	(actor.get("name_tag") as Label3D).visible = false
	_install_sequence()
	_place_dummy()
	avatar.call("play_action", "punch")
	var player := avatar.get("animation_player") as AnimationPlayer
	# A primeira pose já é a guarda; nenhuma mistura com o idle de fuzil.
	player.play("punch", 0.0)
	player.advance(0.0)
	_started = true
	var folder := Stage.capture_folder()
	if not folder.is_empty():
		_capture(folder)

## Usa os clipes já adaptados ao esqueleto deste avatar. O recurso novo fica
## apenas no AnimationPlayer desta instância, sem editar os .tres compartilhados.
func _install_sequence() -> void:
	var clips: Dictionary = avatar.get("ual_clips")
	var jab := clips["punch_jab"][0] as Animation
	var cross := clips["punch_cross"][0] as Animation
	var sequence := Animation.new()
	sequence.resource_name = "JabEsquerdo_DiretoDireito"
	sequence.length = CYCLE
	sequence.loop_mode = Animation.LOOP_LINEAR
	for track in jab.get_track_count():
		var kind := jab.track_get_type(track)
		if kind not in [Animation.TYPE_ROTATION_3D, Animation.TYPE_POSITION_3D, Animation.TYPE_SCALE_3D]:
			continue
		var path := jab.track_get_path(track)
		var other := cross.find_track(path, kind)
		assert(other >= 0, "Direto sem trilha correspondente: " + str(path))
		var dest := sequence.add_track(kind)
		sequence.track_set_path(dest, path)
		sequence.track_set_interpolation_type(dest, Animation.INTERPOLATION_LINEAR)
		var bone_name := str(path.get_subname(0))
		for frame in range(roundi(CYCLE * SAMPLE_FPS) + 1):
			var time := float(frame) / SAMPLE_FPS
			var is_jab := time < JAB_END
			var source := jab if is_jab else cross
			var source_track := track if is_jab else other
			var local_time := time if is_jab else time - JAB_END
			var source_time := _source_time(local_time, JAB_TIMES if is_jab else CROSS_TIMES, JAB_SOURCE if is_jab else CROSS_SOURCE)
			# A outra mão protege o rosto, acompanhando o giro do tronco.
			# Não deixa a mão direita cair para trás durante o jab original.
			var guarding_side := "Right" if is_jab else "Left"
			if _arm_bone(bone_name, guarding_side):
				source_time = 0.0
			match kind:
				Animation.TYPE_ROTATION_3D:
					sequence.rotation_track_insert_key(dest, time, source.rotation_track_interpolate(source_track, source_time))
				Animation.TYPE_POSITION_3D:
					sequence.position_track_insert_key(dest, time, source.position_track_interpolate(source_track, source_time))
				Animation.TYPE_SCALE_3D:
					sequence.scale_track_insert_key(dest, time, source.scale_track_interpolate(source_track, source_time))
	var player := avatar.get("animation_player") as AnimationPlayer
	var library := player.get_animation_library("")
	library.remove_animation("punch")
	library.add_animation("punch", sequence)

static func _arm_bone(bone_name: String, side: String) -> bool:
	for part in ["Shoulder", "Arm", "ForeArm", "Hand"]:
		if bone_name.contains(side + part):
			return true
	return false

static func _source_time(time: float, times: Array, source: Array) -> float:
	for i in range(1, times.size()):
		if time <= float(times[i]):
			var weight := inverse_lerp(float(times[i - 1]), float(times[i]), time)
			return lerpf(float(source[i - 1]), float(source[i]), clampf(weight, 0.0, 1.0))
	return float(source.back())

func _place_dummy() -> void:
	dummy.position = Vector3(0, 0, -distance)
	var actor := dummy.get("actor") as Node3D
	actor.set("target_position", actor.global_position)
	_update_hint()

func _process(delta: float) -> void:
	if Input.is_physical_key_pressed(KEY_LEFT):
		_orbit -= delta * 1.5
	if Input.is_physical_key_pressed(KEY_RIGHT):
		_orbit += delta * 1.5
	var focus := Vector3(0, 1.15, -distance * 0.5)
	camera.position = focus + Vector3(sin(_orbit) * 3.6, 0.4, cos(_orbit) * 3.6)
	camera.look_at(focus)
	if not _started or _paused:
		return
	var step := delta * (0.35 if _slow else 1.0)
	avatar.call("animate", step, 0.0, false, false, false, false, false)
	_elapsed += step
	# Travessia de eventos, em vez de igualdade de quadros: não perde impacto
	# em FPS baixo e não repete dano enquanto o punho permanece estendido.
	while true:
		var event: Array = EVENTS[_event_index % EVENTS.size()]
		var event_time := floorf(float(_event_index) / EVENTS.size()) * CYCLE + float(event[0])
		if _elapsed + 0.000001 < event_time:
			break
		_active_hand = str(event[1])
		if bool(event[2]):
			_strike()
		else:
			sound.call("melee_swing")
		_event_index += 1
	_update_hint()

## Mesma regra de alcance e dano da demonstração anterior.
func _strike() -> void:
	var forward := -avatar.global_basis.z
	var from := avatar.global_position + Vector3(0, 1.35, 0)
	var query := PhysicsRayQueryParameters3D.create(from, from + forward * PUNCH_REACH, HitboxScript.SHOT_MASK)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var body: Object = hit.get("collider")
	if hit.is_empty() or body == null or body.get("actor") == null:
		last_result = "errou"
		dummy.call("_show", "ERROU: fora do alcance (%.1f m)" % PUNCH_REACH)
		return
	var zone := str(body.get("zone")) if body.get("zone") != null else "chest"
	var damage := float(MODES[mode]["damage"]) * (1.5 if zone == "head" else 1.0)
	var what := "JAB ESQUERDO" if _active_hand == "Left" else "DIRETO DIREITO"
	hits += 1
	last_result = "%s %s %d" % [what, zone, roundi(damage)]
	print("golpe: %s acertou %s, dano %d" % [what, zone, roundi(damage)])
	dummy.call("melee_hit", damage, what, zone, hit["position"], hit["normal"])
	sound.call("melee_impact", zone == "head")

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match event.physical_keycode:
		KEY_1:
			mode = "combate"
		KEY_2:
			mode = "sobrevivencia"
		KEY_3:
			_slow = not _slow
		KEY_UP:
			distance = minf(distance + 0.3, 3.0)
			_place_dummy()
		KEY_DOWN:
			distance = maxf(distance - 0.3, 0.65)
			_place_dummy()
		KEY_SPACE:
			_paused = not _paused
	_update_hint()

func _update_hint() -> void:
	var phase := fmod(_elapsed, CYCLE)
	var action := "jab esquerdo" if phase < JAB_END else "direto direito"
	var local_time := phase if phase < JAB_END else phase - JAB_END
	var impact := 0.20 if phase < JAB_END else 0.24
	var stage := "preparação" if local_time < impact - 0.08 else ("extensão / impacto" if local_time < impact + 0.05 else "volta à guarda")
	hint.text = "SOCOS ALTERNADOS  •  %s → %s\n%s: dano %d (cabeça ×1,5) • boneco a %.2f m\n[1/2] modo  [3] %s  [↑/↓] distância  [espaço] %s  [←/→] câmera\nAcertos: %d  •  %s" % [
		action, stage, MODES[mode]["name"], int(MODES[mode]["damage"]), distance,
		"lento 35%" if _slow else "normal", "continuar" if _paused else "pausar", hits,
		last_result if not last_result.is_empty() else "guarda pronta"]

## Amostra poses exatas para comparar antecipação, extensão e recuperação.
func _capture(folder: String) -> void:
	_paused = true
	get_window().size = Vector2i(1100, 800)
	_orbit = 1.05
	DirAccess.make_dir_recursive_absolute(folder)
	var player := avatar.get("animation_player") as AnimationPlayer
	var poses := [[0.0, "01_guarda"], [0.12, "02_preparacao_esquerda"], [0.20, "03_impacto_esquerda"], [0.38, "04_retorno_esquerda"], [0.56, "05_guarda"], [0.68, "06_preparacao_direita"], [0.80, "07_impacto_direita"], [1.02, "08_retorno_direita"], [1.2, "09_guarda_final"]]
	for pose in poses:
		_elapsed = float(pose[0])
		player.seek(_elapsed, true)
		(avatar.get("skeleton") as Skeleton3D).force_update_all_bone_transforms()
		_update_hint()
		await RenderingServer.frame_post_draw
		Stage.save_shot(get_viewport(), folder, str(pose[1]))
	print("poses salvas em " + folder)
	get_tree().quit(0)
