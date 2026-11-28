extends Node3D
## Adapter for Mixamo-rigged avatars (default: the 65-bone Ch31).
## Other Mixamo characters reuse every clip, IK and pose layer here: a subclass
## sets `model_path` / `source_height` in _init() and the clips (authored on the
## Ch31 "mixamorig9_" rig) are remapped to the model's own bone prefix.
## Ch31 rig the shared clips were authored on.
const CLIP_PREFIX := "mixamorig9_"
const CLIP_HIPS_HEIGHT := 0.957042 # Ch31 Hips rest height (m), tools/characters/export_shared_run.gd
const RUN_IN_PLACE := preload("res://assets/personagens/downloaded/movements/run_in_place.tres")
var model_path := "res://assets/personagens/downloaded/avatar.fbx"
## Height of the source mesh (m); the model is scaled to the 1.8 m player.
var source_height := 1.782
## Mixamo models face +Z; the game character faces -Z.
var model_yaw := PI
var bone_prefix := CLIP_PREFIX
const WALK_WITH_RIFLE := preload("res://assets/personagens/downloaded/movements/walk_with_rifle.tres")
const RUN_TO_STOP := preload("res://assets/personagens/downloaded/movements/run_to_stop.tres")
const PUNCH := preload("res://assets/personagens/downloaded/movements/punch.tres")
const ELBOW_PUNCH := preload("res://assets/personagens/downloaded/movements/elbow_punch.tres")
const IDLE_WITH_RIFLE := preload("res://assets/personagens/downloaded/movements/idle_with_rifle.tres")
# Unarmed (GTA-style) locomotion, retargeted by tools/characters/build_unarmed_locomotion.gd.
const IDLE_UNARMED := preload("res://assets/personagens/downloaded/movements/idle_unarmed.tres")
const UNARMED_DIR := "res://assets/personagens/downloaded/movements/"
## 8-way unarmed cycles, by movement angle (0 = forward, +90 = right): the
## forward clip has no suffix ("walk_unarmed"), the others do ("walk_unarmed_left").
const DIRECTION_SUFFIXES := ["", "_forward_right", "_right", "_backward_right", "_backward", "_backward_left", "_left", "_forward_left"]
## Extra degrees past a sector edge before switching (stops flicker on diagonals).
const DIRECTION_HYSTERESIS := 8.0
## Unarmed: below this speed (m/s) the character walks, above it jogs.
const UNARMED_JOG_SPEED := 2.3
## Playback rate limits: past them the stride slides a little instead of the
## legs turning over unnaturally fast (the game moves at 5 m/s, a fast jog).
const UNARMED_RATE_MIN := 0.75
const UNARMED_RATE_MAX := 1.25 # 1,45 dava 4,8 passos/s no trote: frenético
## Teto do ritmo da corrida (sprint de 8 m/s): 1,5× = 4,3 passos/s; acima disso
## as pernas giram rápido demais (o pé escorrega um pouco em vez disso).
const RUN_RATE_MAX := 1.5
## 1/s: quão rápido o ritmo dos ciclos acompanha a velocidade real.
const CLIP_RATE_DAMP := 8.0
## Velocidade de chão dos clipes armados (m/s, personagem de 1,8 m): a corrida
## pelo deslocamento do quadril no arquivo original (2,81 m em 0,7 s); o andar
## pelo pé apoiado, ~9% acima do walk_unarmed (1,48 m/s).
const ARMED_RUN_GROUND_SPEED := 4.06
const ARMED_WALK_GROUND_SPEED := 1.6
## O andar com fuzil não passa disto (mais rápido vira marcha atlética).
const ARMED_WALK_RATE_MAX := 1.7
## Armado para a frente acima disto (m/s) corre em vez de andar; para voltar a
## andar precisa cair ARMED_JOG_HYSTERESIS abaixo (sem piscar no limite).
const ARMED_JOG_SPEED := 3.4
const ARMED_JOG_HYSTERESIS := 0.4
## Clips whose own arm swing is kept (no procedural "relaxed arms" on top).
const NATURAL_ARM_CLIPS := ["run_in_place", "run_to_stop", "idle_unarmed", "sprint_unarmed"]
## Sprint de corpo inteiro (HumanM, addon real-controller): sem arma, Shift para
## a frente acima de SPRINT_CLIP_SPEED. A medida do pé no clipe sai baixa (o
## sprint tem fase de voo); 7 m/s dá 1,14× no sprint de 8 m/s (~4,3 passos/s).
const SPRINT_CLIP_SPEED := 6.2
const SPRINT_GROUND_SPEED := 7.0
const SPRINT_RATE_MIN := 0.85
const SPRINT_RATE_MAX := 1.2

static func _is_stride_clip(clip: String) -> bool:
	return clip in ["run_in_place", "sprint_unarmed", "walk_with_rifle"] or clip.begins_with("walk_unarmed") or clip.begins_with("jog_unarmed")

static func _has_natural_arms(clip: String) -> bool:
	return clip in NATURAL_ARM_CLIPS or clip.begins_with("walk_unarmed") or clip.begins_with("jog_unarmed")
const Grip = preload("res://scripts/characters/swat_grip.gd")
const BackpackModel = preload("res://scripts/survival/backpack_model.gd")
const ToolModel = preload("res://scripts/weapons/tool_model.gd")
## Bones every pose layer needs; a model missing one is rejected (not ready).
const REQUIRED_BONES := ["Hips", "Spine", "Spine1", "Spine2", "Neck", "Head", "LeftArm", "LeftForeArm", "LeftHand", "RightArm", "RightForeArm", "RightHand", "LeftUpLeg", "LeftLeg", "LeftFoot", "RightUpLeg", "RightLeg", "RightFoot", "RightHandMiddle1", "RightHandIndex1", "RightHandPinky1", "LeftHandMiddle1", "LeftHandIndex1", "LeftHandPinky1"]
var skeleton: Skeleton3D
var _source_model: Node3D
var animation_player: AnimationPlayer
var weapon_mount: Node3D
var bound_weapon: Node3D
var weapon_id := "pistol"
var current_clip := ""
var armed := true
var ready_ok := false
var locomotion_active := false
# Aim: the rifle clips hold the gun ~20° right and ~17° down from the body's
# facing (low ready), so the barrel never matched the crosshair. The owner sets
# the world point under the crosshair; the mount turns the barrel onto it
# (pivoting on the trigger hand) and the arm IK follows.
const MAX_AIM_CORRECTION := deg_to_rad(70.0)
var aim_target := Vector3.ZERO
var aim_active := false
var aim_weight := 0.0

var _gathering_audio: AudioStreamPlayer3D

func _ready() -> void:
	_gathering_audio = preload("res://scripts/audio/gathering_audio.gd").new()
	_gathering_audio.position.y = 1.0
	add_child(_gathering_audio)
	var packed := load(model_path) as PackedScene
	if packed == null:
		return
	var model := packed.instantiate() as Node3D
	_source_model = model
	model.name = "Avatar"
	model.rotation.y = model_yaw
	# Scale the source mesh to the 1.8 m player height (real-size weapons depend on it).
	model.scale = Vector3.ONE * (1.8 / source_height)
	add_child(model)
	skeleton = model.find_child("Skeleton3D", true, false) as Skeleton3D
	animation_player = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if skeleton == null:
		return
	if animation_player == null:
		# Static T-pose exports carry no AnimationPlayer: add one beside the skeleton.
		animation_player = AnimationPlayer.new()
		animation_player.name = "AnimationPlayer"
		model.add_child(animation_player)
	for bone_name in REQUIRED_BONES:
		if Grip._bone(skeleton, bone_name) < 0:
			push_warning("Avatar %s sem o osso %s" % [model_path, bone_name])
			return
	var hip_bone := Grip._bone(skeleton, "Hips")
	bone_prefix = String(skeleton.get_bone_name(hip_bone)).trim_suffix("Hips")
	var skeleton_path := String(animation_player.get_node(animation_player.root_node).get_path_to(skeleton))
	var hip_scale := skeleton.get_bone_rest(hip_bone).origin.y / CLIP_HIPS_HEIGHT
	var retarget := bone_prefix != CLIP_PREFIX or skeleton_path != "Skeleton3D" or absf(hip_scale - 1.0) > 0.01
	if retarget:
		_compute_rest_fixes()
	var library := AnimationLibrary.new()
	# Anchor every clip's Hips horizontally at the skeleton rest position, so the
	# visible body stays centred on the character origin (collision, camera,
	# network position). The recorded clips drift up to ~0.76 m forward;
	# vertical bob is kept. CharacterBody3D owns horizontal movement.
	var hip_anchor: Vector3 = skeleton.get_bone_rest(hip_bone).origin
	# Shared run cycle (exported from Ch31's FBX): ~2.8 m per 0.7 s cycle (4 m/s).
	var clips := {"run_in_place": RUN_IN_PLACE, "idle_with_rifle": IDLE_WITH_RIFLE, "walk_with_rifle": WALK_WITH_RIFLE, "run_to_stop": RUN_TO_STOP, "punch": PUNCH, "elbow_punch": ELBOW_PUNCH, "idle_unarmed": IDLE_UNARMED}
	var sprint_clip := load(UNARMED_DIR + "sprint_unarmed.tres") as Animation
	if sprint_clip != null:
		clips["sprint_unarmed"] = sprint_clip
	for gait in ["walk_unarmed", "jog_unarmed"]:
		for suffix in DIRECTION_SUFFIXES:
			var unarmed_clip := load(UNARMED_DIR + gait + suffix + ".tres") as Animation
			if unarmed_clip != null:
				clips[gait + suffix] = unarmed_clip
	for clip_name in clips:
		# Duplicate: the preloaded resources are shared between avatars.
		var clip := (clips[clip_name] as Animation).duplicate() as Animation
		if retarget:
			_retarget_clip(clip, skeleton_path, hip_scale)
		if clip_name == "run_in_place":
			clip.loop_mode = Animation.LOOP_LINEAR
		_make_in_place(clip, hip_anchor)
		library.add_animation(clip_name, clip)
	if animation_player.has_animation_library(""):
		animation_player.remove_animation_library("")
	animation_player.add_animation_library("", library)
	_load_ual_clips(skeleton_path, hip_scale, retarget, hip_anchor)
	animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	weapon_mount = Node3D.new()
	weapon_mount.name = "WeaponMount"
	skeleton.add_child(weapon_mount)
	for side in ["Right", "Left"]:
		var marker := Marker3D.new()
		marker.name = side + "Grip"
		weapon_mount.add_child(marker)
	ready_ok = true
	_play_clip("idle_with_rifle", 1.0)

func is_visual_ready() -> bool:
	return ready_ok

# --- Correções de rest pose no retarget (humanos MPFB/MakeHuman) ---
# Os eixos locais dos ossos dos humanos MPFB são os do Ch31 (a cópia de rotação acerta a
# direção de todos os membros), mas duas partes da malha ficam em outra posição
# dentro desse referencial:
# - Pé: no Ch31 o pé de repouso aponta ~18° mais para baixo; no MPFB o pé herdava
#   esse ângulo e o dedão afundava ~3 cm no chão em quase todo clipe.
#   Correção: o pé gira a partir do rest DELE pelo mesmo tanto que o do Ch31
#   (chave * C, C = rest global Ch31⁻¹ * rest global do modelo); o dedão recebe
#   C⁻¹ * chave para manter a direção que já tinha.
# - Mão: a linha indicador→mindinho do MPFB está ~30° girada em volta do eixo da
#   mão; palma e dedos ficavam no plano errado nos clipes. Correção: torção fixa
#   em volta do dedo médio (chave * T). As pegadas (arma, cajado, nado) não
#   mudam: elas já se calibram pela posição dos dedos.
## Rest global dos pés do Ch31 (mixamorig9_, avatar.fbx), onde os clipes foram feitos.
const CLIP_FOOT_REST := {
	"LeftFoot": Quaternion(0.065333, 0.485401, 0.868524, -0.076051),
	"RightFoot": Quaternion(-0.062220, 0.490038, 0.866175, 0.075712),
}
## Linha indicador→mindinho da mão do Ch31, no espaço local do osso da mão.
const CLIP_HAND_ACROSS := {
	"LeftHand": Vector3(-0.997896, 0.062659, 0.016634),
	"RightHand": Vector3(0.989653, 0.142438, 0.017295),
}
## Abaixo disso (graus) o modelo já bate com o Ch31 e nada é corrigido.
const REST_FIX_MIN_DEG := 2.0
## Liga/desliga as correções (para comparar no editor).
@export var rest_fixes_enabled := true
## sufixo do osso -> [Quaternion, multiplica à direita?]
var _rest_fixes := {}

func _compute_rest_fixes() -> void:
	_rest_fixes.clear()
	if not rest_fixes_enabled:
		return
	for side in ["Left", "Right"]:
		var foot := Grip._bone(skeleton, side + "Foot")
		if foot >= 0:
			var c: Quaternion = (CLIP_FOOT_REST[side + "Foot"] as Quaternion).inverse() * skeleton.get_bone_global_rest(foot).basis.get_rotation_quaternion()
			c = c.normalized()
			if rad_to_deg(c.get_angle()) > REST_FIX_MIN_DEG:
				_rest_fixes[side + "Foot"] = [c, true]
				_rest_fixes[side + "ToeBase"] = [c.inverse(), false]
		var hand := Grip._bone(skeleton, side + "Hand")
		var middle := Grip._bone(skeleton, side + "HandMiddle1")
		var index := Grip._bone(skeleton, side + "HandIndex1")
		var pinky := Grip._bone(skeleton, side + "HandPinky1")
		if hand < 0 or middle < 0 or index < 0 or pinky < 0:
			continue
		var axis := skeleton.get_bone_rest(middle).origin.normalized()
		var mine := skeleton.get_bone_rest(index).origin - skeleton.get_bone_rest(pinky).origin
		var theirs: Vector3 = CLIP_HAND_ACROSS[side + "Hand"]
		mine = (mine - axis * mine.dot(axis)).normalized()
		theirs = (theirs - axis * theirs.dot(axis)).normalized()
		var angle := mine.signed_angle_to(theirs, axis)
		if absf(rad_to_deg(angle)) > REST_FIX_MIN_DEG:
			_rest_fixes[side + "Hand"] = [Quaternion(axis, angle), true]

## Moves a Ch31 clip onto this model's rig: bone names get the model prefix,
## the skeleton path follows the model hierarchy, and only the Hips keeps its
## position track (scaled to this rig's hip height). Other position/scale
## tracks would force Ch31's bone lengths onto a differently built body.
## Rotations transfer as-is: Mixamo rigs share the T-pose rest orientation.
func _retarget_clip(clip: Animation, skeleton_path: String, hip_scale: float) -> void:
	for track in range(clip.get_track_count() - 1, -1, -1):
		var bone := String(clip.track_get_path(track)).get_slice(":", 1)
		var suffix := bone.trim_prefix(CLIP_PREFIX)
		if suffix.begins_with("mixamorig"):
			suffix = suffix.get_slice(":", 1) if suffix.contains(":") else suffix.substr(suffix.find("_") + 1)
		var target := bone_prefix + suffix
		var type := clip.track_get_type(track)
		if skeleton.find_bone(target) < 0 or type == Animation.TYPE_SCALE_3D or (type == Animation.TYPE_POSITION_3D and suffix != "Hips"):
			clip.remove_track(track)
			continue
		clip.track_set_path(track, NodePath(skeleton_path + ":" + target))
		if type == Animation.TYPE_ROTATION_3D and _rest_fixes.has(suffix):
			var fix: Quaternion = _rest_fixes[suffix][0]
			var right: bool = _rest_fixes[suffix][1]
			for key in clip.track_get_key_count(track):
				var q: Quaternion = clip.track_get_key_value(track, key)
				clip.track_set_key_value(track, key, (q * fix if right else fix * q).normalized())
		if type == Animation.TYPE_POSITION_3D:
			for key in clip.track_get_key_count(track):
				clip.track_set_key_value(track, key, (clip.track_get_key_value(track, key) as Vector3) * hip_scale)

func _make_in_place(clip: Animation, hip_anchor: Vector3) -> void:
	var hips_name := bone_prefix + "Hips"
	for track in range(clip.get_track_count() - 1, -1, -1):
		if clip.track_get_type(track) != Animation.TYPE_POSITION_3D or not String(clip.track_get_path(track)).ends_with(":" + hips_name):
			continue
		for key in clip.track_get_key_count(track):
			var position: Vector3 = clip.track_get_key_value(track, key)
			clip.track_set_key_value(track, key, Vector3(hip_anchor.x, position.y, hip_anchor.z))

func configure_weapon(id: String, _model_scale: float = 1.0) -> void:
	weapon_id = id

func bind_weapon(model: Node3D) -> void:
	bound_weapon = model
	if bound_weapon != null:
		bound_weapon.set_meta("weapon_id", weapon_id)
		var hand := Grip._bone(skeleton, "RightHand")
		if hand >= 0:
			_firearm_last_wrist = skeleton.get_bone_global_pose(hand).origin
			_firearm_last_wrist_valid = true
		_update_weapon_mount()
		_finish_firearm_contact(false, false)

func set_armed(value: bool) -> void:
	armed = value

# --- Pistola baixa -------------------------------------------------------
# Sem mirar nem atirar, a pistola fica na mão direita ao lado do quadril, cano
# para baixo e para a frente; a mão esquerda solta. Antes ela ficava sempre
# esticada na frente do peito apontando para a mira (braços "levantados").
# Quem controla diz se a arma está pronta (set_weapon_ready); no clique o
# player chama raise_weapon_now() para o tiro já sair do cano levantado.
const PISTOL_LOW_PITCH := deg_to_rad(62.0) # cano abaixo da horizontal
const PISTOL_LOW_RATE := 7.0 # 1/s para baixar (subir é imediato no tiro)
const PISTOL_RAISE_RATE := 12.0
var weapon_ready := true
var _pistol_low := 0.0

func set_weapon_ready(value: bool) -> void:
	weapon_ready = value

## Levanta a arma já neste quadro (o tiro sai da ponta do cano).
func raise_weapon_now() -> void:
	weapon_ready = true
	_pistol_low = 0.0
	_run_carry = 0.0 # o primeiro tiro nunca sai da postura baixa
	_long_low = 0.0
	if aim_active:
		aim_weight = 1.0
	if ready_ok:
		# Postura da UAL: os braços já estão na pose (não passa pela IK da arma, que
		# os puxaria e o cano saltava); só reaponta a arma na mão e toca o recuo.
		if _stance > 0.001 and armed and is_instance_valid(bound_weapon):
			_stance_shot = 0.0
			_stance_mount(1.0)
		else:
			_update_weapon_mount()

func _update_pistol_low(delta: float) -> void:
	var low := armed and weapon_id == "pistol" and not weapon_ready
	_pistol_low = move_toward(_pistol_low, 1.0 if low else 0.0, delta * (PISTOL_LOW_RATE if low else PISTOL_RAISE_RATE))

## Pistola baixa de verdade (já abaixada, sem recarga): o corpo usa a
## locomoção sem arma (braços balançam soltos como sem arma) e a pistola vai
## na mão direita do clipe. Antes o corpo seguia o clipe de fuzil e a IK
## prendia a mão no quadril e dobrava a esquerda: braços "em cruz"/encolhidos.
func _pistol_carry() -> bool:
	return armed and weapon_id == "pistol" and not weapon_ready and not reloading and not _shield_in_hand()

## Corpo (clipes, pernas, braços) no modo armado? A pistola (uma mão, leve)
## usa sempre a locomoção sem arma: baixa, o braço balança com ela; pronta,
## só os braços vão para a mira. Os clipes de fuzil torciam o tronco de lado.
func _body_armed() -> bool:
	return armed and weapon_id != "pistol" and not _stance_on()

# --- Postura de tiro da UAL (igual ao fps-tatico) ---------------------------
# Arma de fogo pronta: pernas na locomoção sem arma (como a pistola pronta,
# com o quadril virando para o movimento e o peito de volta para a mira); tronco
# e braços na pose de mira de pistola da UAL (duas mãos esticadas na arma),
# misturada com a de cima/baixo pela inclinação da mira; o tiro toca o recuo da
# UAL por cima. A arma vai na mão direita da pose, apontando para a mira — os
# braços não são mais puxados até a arma pela IK. Correndo (Shift), recarregando,
# nadando, deitado, com escudo ou em ação, volta o sistema de antes.
const STANCE_WEAPONS := ["pistol", "smg", "rifle", "shotgun", "sniper"]
const STANCE_RATE := 7.0 # 1/s para entrar/sair da postura
# Inclinação da mira que dá a pose toda de cima / de baixo (o "cima" da UAL é quase vertical).
const STANCE_PITCH_UP := deg_to_rad(95.0)
const STANCE_PITCH_DOWN := deg_to_rad(60.0)
const STANCE_SHOT_FADE := 0.15 # s
var ual_stance := true
var _stance := 0.0
var _stance_running := false
var _stance_shot := -1.0

# --- Locomoção limpa = controlador de animação do Linha de Fogo ---------------
# Mesmo esquema do fps-tatico/scripts/avatar.gd (soldados): pernas e quadril dos
# clipes de locomoção da UAL misturados pela velocidade (parado 0, andar 2,3,
# trote 4,8, sprint 6,6 m/s, como o BlendSpace1D de lá), agachado misturado por
# agachamento (parado/andando), pulo pelo clipe "jump" da UAL; sempre de frente,
# sem giro de quadril nem passadas direcionais (de ré o passo roda para trás).
# Os clipes andam numa fase comum (um passo não "pula" ao trocar de mistura).
# Nadar, deitar, escalar, ferramentas etc. continuam nas camadas do Campo de Fogo
# (o Linha de Fogo não tem essas animações).
const CLEAN_POINTS := [["idle", 0.0], ["walk", 2.3], ["jog_fwd", 4.8], ["sprint", 6.6]]
const CLEAN_CROUCH_POINTS := [["crouch_idle", 0.0], ["crouch_fwd", 2.0]]
const CLEAN_AIR_RATE := 6.0 # 1/s (avatar.gd: move_toward 6/s)
var clean_locomotion := false
var _clean_phase := 0.0
var _clean_air := 0.0
var _clean_air_time := 0.0
var _clean_speed := 0.0
const CLEAN_SPEED_RATE := 14.0 # m/s por segundo na mistura
var _clean_lift := 0.0 # m que o quadril desce para os pés tocarem o chão
const CLEAN_LIFT_RATE := 0.6 # m/s
var _clean_backward := false
## Compatibilidade com ferramentas/testes: clipe de maior peso no momento.
var _clean_clip := "idle"

## Pesos de uma mistura 1D: [[clipe, peso], ...] entre os dois pontos vizinhos.
func _clean_weights(points: Array, x: float) -> Array:
	if x <= float(points[0][1]):
		return [[points[0][0], 1.0]]
	for i in range(points.size() - 1):
		var a: float = points[i][1]
		var b: float = points[i + 1][1]
		if x <= b:
			var t := (x - a) / maxf(b - a, 0.001)
			return [[points[i][0], 1.0 - t], [points[i + 1][0], t]]
	return [[points[points.size() - 1][0], 1.0]]

func _apply_clean_locomotion() -> void:
	# Velocidade da mistura suavizada (frear/sair do chão não troca de clipe de uma vez);
	# no ar continua a do chão (o passo segue por baixo do pulo).
	var target_speed := _planar_speed if (locomotion_active or _airborne) else 0.0
	_clean_speed = move_toward(_clean_speed, target_speed, _last_delta * CLEAN_SPEED_RATE)
	var speed := _clean_speed
	var stand := _clean_weights(CLEAN_POINTS, speed)
	var low := _clean_weights(CLEAN_CROUCH_POINTS, speed)
	var crouch := _smooth(crouch_weight)
	# Fase comum: avança pelo comprimento do clipe de maior peso (passo coerente).
	var lead := ""
	var lead_w := -1.0
	for entry in stand + low:
		var w: float = entry[1] * (crouch if entry in low else 1.0 - crouch)
		if w > lead_w and ual_clips.has(entry[0]):
			lead = entry[0]
			lead_w = w
	if lead.is_empty():
		return
	_clean_clip = lead
	var lead_len := maxf((ual_clips[lead][0] as Animation).length, 0.01)
	_clean_phase = fposmod(_clean_phase + _last_delta / lead_len * (-1.0 if _clean_backward and speed > 0.3 else 1.0), 1.0)
	# Primeiro o clipe de maior peso inteiro; os outros entram por cima com o peso relativo.
	_blend_clean(lead, 1.0)
	var acc := lead_w
	for entry in stand + low:
		var w: float = entry[1] * (crouch if entry in low else 1.0 - crouch)
		if entry[0] == lead or w <= 0.001:
			continue
		acc += w
		_blend_clean(entry[0], w / acc)
	# Pulo: o clipe "jump" da UAL por cima de tudo (camada de ar do Linha de Fogo).
	_clean_air = move_toward(_clean_air, 1.0 if _airborne else 0.0, _last_delta * CLEAN_AIR_RATE)
	_clean_air_time = _clean_air_time + _last_delta if _airborne else 0.0
	if _clean_air > 0.001 and ual_clips.has("jump"):
		var jump: Animation = ual_clips["jump"][0]
		_blend_ual("jump", fposmod(_clean_air_time, jump.length), _smooth(_clean_air), "full", true)
	_clean_ground_feet()

func _blend_clean(clip: String, weight: float) -> void:
	if not ual_clips.has(clip) or weight <= 0.001:
		return
	var anim: Animation = ual_clips[clip][0]
	_blend_ual(clip, _clean_phase * anim.length, weight, "full", true)

## No chão, o pé mais baixo encosta onde ele fica em repouso: os clipes da UAL têm
## o quadril na altura do corpo deles (no agachado os pés flutuavam ~8 cm).
func _clean_ground_feet() -> void:
	var hips := Grip._bone(skeleton, "Hips")
	if hips < 0:
		return
	var lowest := INF
	var rest_lowest := INF
	for side in ["Left", "Right"]:
		for part in ["Foot", "ToeBase"]:
			var bone := Grip._bone(skeleton, side + part)
			if bone < 0:
				continue
			lowest = minf(lowest, skeleton.get_bone_global_pose(bone).origin.y)
			rest_lowest = minf(rest_lowest, skeleton.get_bone_global_rest(bone).origin.y)
	if lowest == INF:
		return
	# Suave e só fora da pose de pulo: no pouso as pernas ainda vêm encolhidas e a
	# correção de uma vez dava um tranco (tests/avatar_motion_smoothness.gd).
	var target := 0.0 if _airborne else (lowest - rest_lowest) * (1.0 - _smooth(_clean_air))
	_clean_lift = move_toward(_clean_lift, target, _last_delta * CLEAN_LIFT_RATE)
	if absf(_clean_lift) < 0.003:
		return
	var pose := skeleton.get_bone_global_pose(hips)
	pose.origin.y -= _clean_lift
	skeleton.set_bone_global_pose(hips, pose)

func _stance_on() -> bool:
	return ual_stance and armed and weapon_id in STANCE_WEAPONS and weapon_ready and (not reloading or clean_locomotion) \
		and not _stance_running and swim_weight <= 0.01 and not prone_requested and work_action.is_empty() \
		and not _shield_in_hand() and not showcase_ready and ual_clips.has("pistol_aim_neutral")

func _update_stance(delta: float, running: bool) -> void:
	_stance_running = running
	_stance = move_toward(_stance, 1.0 if _stance_on() else 0.0, delta * STANCE_RATE)
	if _stance_shot >= 0.0:
		_stance_shot += delta
		var shot: Array = ual_clips.get("pistol_shoot", [])
		if shot.is_empty() or _stance_shot >= (shot[0] as Animation).length:
			_stance_shot = -1.0

## Tronco e braços na pose de mira da UAL; depois a arma vai para a mão.
func _apply_ual_stance() -> void:
	var w := _smooth(_stance)
	var p := clampf(_aim_pitch / (STANCE_PITCH_UP if _aim_pitch > 0.0 else STANCE_PITCH_DOWN), -1.0, 1.0)
	_blend_ual("pistol_aim_neutral", 0.08, w, "stance", false)
	if p > 0.01:
		_blend_ual("pistol_aim_up", 0.08, w * p, "stance", false)
	elif p < -0.01:
		_blend_ual("pistol_aim_down", 0.08, w * -p, "stance", false)
	if _stance_shot >= 0.0:
		var shot: Animation = ual_clips["pistol_shoot"][0]
		var fade := clampf((shot.length - _stance_shot) / STANCE_SHOT_FADE, 0.0, 1.0)
		_blend_ual("pistol_shoot", _stance_shot, w * fade, "stance", false)
	# Recarga do Linha de Fogo: o clipe da UAL esticado no tempo de recarga do jogo;
	# a arma segue a mão direita e a esquerda faz o caminho do carregador (sem IK).
	if reloading and clean_locomotion and ual_clips.has("pistol_reload"):
		var reload_clip: Animation = ual_clips["pistol_reload"][0]
		var progress := clampf(_reload_time / RELOAD_SECONDS, 0.0, 1.0)
		_blend_ual("pistol_reload", progress * reload_clip.length, w * _smooth(_reload_weight), "stance", false)
	_stance_mount(w)

## Arma na mão direita da pose (empunhadura no pulso animado), cano para a mira.
func _stance_mount(w: float) -> void:
	var hand := Grip._bone(skeleton, "RightHand")
	var muzzle := bound_weapon.get_node_or_null("Muzzle") as Marker3D
	var grip := bound_weapon.get_node_or_null("RightGrip") as Marker3D
	if hand < 0 or muzzle == null or grip == null or weapon_mount == null:
		return
	var before := weapon_mount.transform
	# Começa nivelada, de frente para onde o corpo olha (modelo: frente = +Z).
	weapon_mount.transform = Transform3D(Basis(Vector3.UP, PI), weapon_mount.transform.origin)
	var wrist := skeleton.get_bone_global_pose(hand).origin
	for pass_index in 2:
		weapon_mount.position += wrist - Grip.wrist_target(skeleton, weapon_mount, "Right")
		var target := aim_target
		if not aim_active or aim_target == Vector3.ZERO:
			target = muzzle.global_position + skeleton.global_basis * (Basis(Vector3.RIGHT, -_aim_pitch) * Vector3.BACK) * 20.0
		var axis := -bound_weapon.global_basis.z
		var wanted := target - muzzle.global_position
		if axis.length_squared() < 0.000001 or wanted.length_squared() < 0.25:
			break
		var turn := Basis(Quaternion(axis.normalized(), wanted.normalized()))
		var pivot := grip.global_position
		var frame := weapon_mount.global_transform
		frame.basis = turn * frame.basis
		frame.origin = pivot + turn * (frame.origin - pivot)
		weapon_mount.global_transform = frame
	weapon_mount.position += wrist - Grip.wrist_target(skeleton, weapon_mount, "Right")
	if w < 0.999:
		weapon_mount.transform = before.interpolate_with(weapon_mount.transform, w)
	# Sem escala residual das contas de giro: o tamanho da arma (WeaponProportions.apply
	# lê a escala do pai) fica idêntico a cada troca de arma.
	weapon_mount.transform.basis = weapon_mount.transform.basis.orthonormalized()
	_stance_hands(w)

## Mãos na arma: a direita fecha no punho e a esquerda vai para o apoio do modelo
## (guarda-mão nas armas longas; na pistola, envolvendo a mão do gatilho). Se o
## braço de apoio não alcança, a arma recua para perto do corpo, como na montagem normal.
func _stance_hands(w: float, carry_weight: float = 0.0, fit_support: bool = true) -> void:
	for side in ["Right", "Left"]:
		var source := bound_weapon.get_node_or_null(side + "Grip") as Marker3D
		var marker := weapon_mount.get_node_or_null(side + "Grip") as Marker3D
		if source and marker:
			marker.position = weapon_mount.to_local(source.global_position)
	if w <= 0.001:
		return
	var sides: Array[String] = ["Right"]
	var reload_hand := reloading and clean_locomotion # mão esquerda no carregador (clipe de recarga)
	if bound_weapon.get_node_or_null("LeftGrip") != null and weapon_mount.get_node_or_null("LeftGrip") != null and not _shield_in_hand() and not reload_hand:
		sides.append("Left")
	# A arma recua até os dois braços ficarem com folga (cotovelo nunca travado reto).
	for iteration in range(10):
		var moved := false
		for side in sides:
			if side == "Left" and not fit_support:
				continue
			var upper: int = Grip._bone(skeleton, side + "Arm")
			var lower: int = Grip._bone(skeleton, side + "ForeArm")
			var hand: int = Grip._bone(skeleton, side + "Hand")
			if upper < 0 or lower < 0 or hand < 0:
				continue
			var origin: Vector3 = skeleton.get_bone_global_pose(upper).origin
			var target: Vector3 = _stance_wrist(side)
			var reach_limit := lerpf(float(STANCE_MAX_REACH[side]), 0.96, carry_weight)
			var reach: float = (skeleton.get_bone_rest(lower).origin.length() + skeleton.get_bone_rest(hand).origin.length()) * reach_limit
			if origin.distance_to(target) > reach:
				weapon_mount.position -= (target - origin).normalized() * (origin.distance_to(target) - reach)
				moved = true
		if not moved:
			break
	for side in sides:
		# O suporte ja mistura a postura; a palma permanece nele durante a transicao.
		var ax := _stance_axes()
		var carry_pole := Vector3.DOWN + (ax.x if side == "Right" else -ax.x) * 0.3
		var pole := _stance_pole(side).lerp(carry_pole, carry_weight)
		Grip._solve_to_target(skeleton, side, _stance_wrist(side), _stance_hand_basis(side), pole)
		if side == "Right":
			_close_shield_fingers(Grip._bone(skeleton, "RightHand"), "Right", true)
		else:
			Grip._close_fingers(skeleton, side)

## Ossos de um braço (braço, antebraço, mão e dedos).
func _arm_chain(side: String) -> Array[int]:
	var bones: Array[int] = []
	for part in ["Arm", "ForeArm", "Hand"]:
		var b := Grip._bone(skeleton, side + part)
		if b >= 0:
			bones.append(b)
	for finger in ["Thumb", "Index", "Middle", "Ring", "Pinky"]:
		for i in [1, 2, 3]:
			var b := Grip._bone(skeleton, "%sHand%s%d" % [side, finger, i])
			if b >= 0:
				bones.append(b)
	return bones

# --- Mãos na postura ---------------------------------------------------------
# Referencial da arma (espaço do esqueleto): b = cano (frente), u = cima da arma,
# r = direita da arma. Cada mão tem: para onde os dedos saem do pulso (F), para
# que lado fica o indicador (A, do mindinho ao indicador), onde fica o centro da
# palma (encostado na superfície, não dentro da arma) e para onde o cotovelo aponta.
# Mão direita: no punho, dorso para fora, dedos dando a volta pela frente, indicador em cima.
# Esquerda em arma longa: por baixo do guarda-mão, palma para cima, dedos subindo pelo lado direito.
# Esquerda na pistola: envolvendo a mão do gatilho pelo lado esquerdo, indicador sob o guarda-mato.
const STANCE_MAX_REACH := {"Right": 0.97, "Left": 0.86} # fração do braço esticado

func _stance_axes() -> Basis:
	var inv := skeleton.global_basis.orthonormalized().inverse()
	var b := (inv * -bound_weapon.global_basis.z).normalized()
	var u := inv * bound_weapon.global_basis.y
	u = (u - b * u.dot(b)).normalized()
	var r := b.cross(u).normalized()
	return Basis(r, u, b)

func _stance_long_gun() -> bool:
	return weapon_id != "pistol"

## Centro da palma = ponto de empunhadura do modelo da arma (RightGrip / LeftGrip de
## WeaponProportions.gd): eles já ficam na superfície (punho do lado direito, apoio por
## baixo do guarda-mão; na pistola, ao lado da mão do gatilho). tests/weapon_proportions.gd
## confere a palma nesses pontos.
func _stance_palm(side: String) -> Vector3:
	return weapon_mount.transform * (weapon_mount.get_node(side + "Grip") as Marker3D).position

func _stance_hand_basis(side: String) -> Basis:
	var ax := _stance_axes()
	var r := ax.x
	var u := ax.y
	var b := ax.z
	# Dedos (F) e palma (P); no rig dos dois lados a palma fica em indicador × dedos,
	# então o lado do indicador é F × P (medido com tools/characters/capture_hands.gd).
	var fingers: Vector3
	var palm: Vector3
	if side == "Right":
		# Armas longas: braço mais dobrado, antebraço subindo até o punho; dedos nivelados.
		fingers = b * 0.7 - r * 0.55 + u * (0.05 if _stance_long_gun() else -0.15)
		palm = -r * 0.8 - b * 0.35
	elif _stance_long_gun():
		fingers = b * 0.65 + r * 0.7 + u * 0.05
		palm = u * 0.9 - r * 0.3
	else:
		fingers = b * 0.72 + r * 0.5 - u * 0.12
		palm = r * 0.85 - b * 0.25
	fingers = fingers.normalized()
	palm = (palm - fingers * palm.dot(fingers)).normalized()
	var x := fingers.cross(palm).normalized()
	var middle := Grip._bone(skeleton, side + "HandMiddle1")
	var index := Grip._bone(skeleton, side + "HandIndex1")
	var pinky := Grip._bone(skeleton, side + "HandPinky1")
	var rest_fingers := skeleton.get_bone_rest(middle).origin.normalized()
	var rest_across := skeleton.get_bone_rest(index).origin - skeleton.get_bone_rest(pinky).origin
	var rest_x := (rest_across - rest_fingers * rest_across.dot(rest_fingers)).normalized()
	var rest_frame := Basis(rest_x, rest_fingers, rest_x.cross(rest_fingers).normalized())
	return Basis(x, fingers, x.cross(fingers).normalized()) * rest_frame.inverse()

## Pulso = centro da palma recuado pelo comprimento da palma na orientação da mão.
func _stance_wrist(side: String) -> Vector3:
	return _stance_palm(side) - _stance_hand_basis(side) * Grip.palm_offset(skeleton, side)

func _stance_pole(side: String) -> Vector3:
	var ax := _stance_axes()
	var out := ax.x if side == "Right" else -ax.x
	if side == "Left" and _stance_long_gun():
		return -ax.y * 0.9 + out * 0.25 # cotovelo de apoio por baixo da arma
	if side == "Right":
		return out * 0.85 - ax.y * 0.5 # cotovelo do gatilho aberto para o lado
	return -ax.y * 0.5 + out * 0.85 # apoio da pistola: cotovelo aberto para fora e um pouco para baixo

## Arma longa baixa andando/correndo: o walk_with_rifle anda com a arma no
## ombro (mirando) e o run_in_place leva o cano reto na altura do peito. Sem mirar/atirar, o tronco e os braços vêm do idle_with_rifle
## (arma no colo, cano para baixo), como quem anda com o fuzil baixo.
const LONG_LOW_RATE := 6.0 # 1/s
var _long_low := 0.0

func _apply_long_gun_low() -> void:
	var want := not (clean_locomotion and (_planar_speed > 2.3 or _run_carry > 0.001)) and armed and weapon_id not in ["pistol", "bow"] and not weapon_ready and not aim_active and current_clip in ["walk_with_rifle", "run_in_place"] and _reload_weight <= 0.001 and not _shield_in_hand()
	_long_low = move_toward(_long_low, 1.0 if want else 0.0, _last_delta * LONG_LOW_RATE)
	if _long_low <= 0.001 or not animation_player.has_animation("idle_with_rifle"):
		return
	var clip := animation_player.get_animation("idle_with_rifle")
	var t := fmod(Time.get_ticks_msec() / 1000.0, maxf(clip.length, 0.01))
	_blend_anim(clip, _tracks_of("idle_with_rifle"), t, _smooth(_long_low), "upper", false)

# Corrida de transporte: as pernas e o tronco continuam no ciclo original.
# Só a arma e os braços entram nesta camada; nada de congelar a coluna no idle.
const RUN_CARRY_IN := 6.0
const RUN_CARRY_OUT := 6.0
var _run_carry := 0.0
var _run_carry_sprint := 0.0

func _update_run_carry(delta: float) -> void:
	var want := clean_locomotion and armed and weapon_id in STANCE_WEAPONS and weapon_id != "pistol" \
		and not weapon_ready and not aim_active and _planar_speed > 2.3 and not _airborne \
		and crouch_weight < 0.01 and swim_weight < 0.01 and prone_weight < 0.01 \
		and not prone_requested and not reloading and work_action.is_empty() and not bow_active \
		and not _shield_in_hand() and not showcase_ready
	_run_carry = move_toward(_run_carry, 1.0 if want else 0.0, delta * (RUN_CARRY_IN if want else RUN_CARRY_OUT))
	_run_carry_sprint = _damp(_run_carry_sprint, clampf((_planar_speed - 4.6) / 2.0, 0.0, 1.0), 6.0)

func _apply_run_carry() -> void:
	if _run_carry <= 0.001 or not armed or weapon_id not in STANCE_WEAPONS or weapon_id == "pistol" or not is_instance_valid(bound_weapon):
		return
	var shoulder_bone := Grip._bone(skeleton, "RightArm")
	if shoulder_bone < 0:
		return
	var w := _smooth(_run_carry)
	var before := weapon_mount.transform
	var up := skeleton.global_basis.y.normalized()
	var forward := skeleton.global_basis.z.normalized()
	var left := up.cross(forward).normalized()
	# Balanço ligado à passada, nunca ao relógio do sistema. Oscilação pequena:
	# a arma tem massa, não bombeia como um braço desarmado.
	var phase := _clean_phase * TAU
	var sway := sin(phase)
	var bob := cos(phase * 2.0)
	var down := deg_to_rad(lerpf(32.0, 42.0, _run_carry_sprint) + bob * 1.5)
	var barrel := forward.rotated(up, deg_to_rad(20.0) + sway * 0.025).rotated(left, down).normalized()
	var weapon_up := (up - barrel * up.dot(barrel)).normalized()
	var target := Basis(weapon_up.cross(-barrel).normalized(), weapon_up, -barrel)
	var local_basis := weapon_mount.global_basis.inverse() * bound_weapon.global_basis
	weapon_mount.global_basis = target * local_basis.orthonormalized().inverse()
	# Coronha fora da axila; braços dobrados e a mão de apoio sob o guarda-mão.
	var shoulder := skeleton.to_global(skeleton.get_bone_global_pose(shoulder_bone).origin)
	var length := float((bound_weapon.get_meta("dimensions_m", Vector3(0, 0, 0.8)) as Vector3).z)
	var wrist := shoulder + forward * (0.24 + maxf(length - 0.8, 0.0) * 0.3) \
		- up * (0.28 + bob * 0.008) + left * (-0.035 + sway * 0.012)
	weapon_mount.global_position += wrist - skeleton.to_global(_stance_wrist("Right"))
	if w < 0.999:
		weapon_mount.transform = before.interpolate_with(weapon_mount.transform, w)
	weapon_mount.transform.basis = weapon_mount.transform.basis.orthonormalized()
	_stance_hands(1.0, w)
	# A torção da corrida pode aproximar a coronha da mandíbula, mesmo com
	# as mãos alcançando a arma. Afasta a ponta da coronha da cabeça e resolve
	# a empunhadura de novo (a cabeça não deve ser um apoio para o fuzil).
	var head_bone := Grip._bone(skeleton, "Head")
	var muzzle := bound_weapon.get_node_or_null("Muzzle") as Marker3D
	if head_bone >= 0 and muzzle != null:
		var head := skeleton.to_global(skeleton.get_bone_global_pose(head_bone).origin)
		for iteration in 6:
			var stock := muzzle.global_position + bound_weapon.global_basis.z.normalized() * length
			var offset := stock - head
			var gap := offset.length()
			if gap >= 0.145 * w or gap < 0.0001:
				break
			weapon_mount.global_position += offset / gap * (0.145 * w - gap)
			_stance_hands(1.0, w)

## Giro do quadril da pistola pronta andando de lado (ver _play_unarmed).
var _aim_hip_target := 0.0
var _aim_hip_yaw := 0.0

func _apply_aim_hip_turn() -> void:
	_aim_hip_yaw = lerp_angle(_aim_hip_yaw, _aim_hip_target, minf(1.0, _last_delta * ARMED_LEGS_HIP_RATE))
	var hips := Grip._bone(skeleton, "Hips")
	var left := Grip._bone(skeleton, "LeftArm")
	var right := Grip._bone(skeleton, "RightArm")
	if hips < 0 or left < 0 or right < 0:
		return
	if absf(_aim_hip_yaw) > 0.001:
		skeleton.set_bone_pose_rotation(hips, (Quaternion(Vector3.UP, -_aim_hip_yaw) * skeleton.get_bone_pose_rotation(hips)).normalized())
	# Pistola pronta: peito de frente para a mira (sem o giro do quadril nem o
	# balanço de ombros da corrida, que levava a arma junto).
	var ready_w := 0.0
	if armed and (weapon_id == "pistol" or _stance_on()) and not _pistol_carry():
		ready_w = 1.0 - _smooth(_pistol_low)
	if ready_w <= 0.001 and absf(_aim_hip_yaw) <= 0.001:
		return
	var rest := skeleton.get_bone_global_rest(right).origin - skeleton.get_bone_global_rest(left).origin
	var now := skeleton.get_bone_global_pose(right).origin - skeleton.get_bone_global_pose(left).origin
	var a := Vector2(rest.x, rest.z)
	var b := Vector2(now.x, now.z)
	if a.length_squared() < 0.000001 or b.length_squared() < 0.000001:
		return
	# Sem a pistola pronta, só desfaz o giro do quadril.
	var yaw := lerpf(_aim_hip_yaw, -b.angle_to(a), ready_w)
	var column: Array[int] = []
	for bone_name in ["Spine", "Spine1", "Spine2"]:
		var bone := Grip._bone(skeleton, bone_name)
		if bone >= 0:
			column.append(bone)
	for bone in column:
		Grip._set_global_rotation(skeleton, bone, Basis(Vector3.UP, yaw / column.size()) * skeleton.get_bone_global_pose(bone).basis)

## Pistola na mão direita como o clipe a deixou, cano para baixo e para a
## frente (espaço do esqueleto).
func _pistol_low_transform() -> Transform3D:
	var chest := Grip._bone(skeleton, "Spine2")
	var hand := Grip._bone(skeleton, "RightHand")
	var grip := weapon_mount.get_node_or_null("RightGrip") as Marker3D
	if chest < 0 or hand < 0 or grip == null:
		return weapon_mount.transform
	var forward := skeleton.get_bone_global_pose(chest).basis.orthonormalized() * Vector3.BACK # Mixamo: frente = +Z
	forward.y = 0.0
	if forward.length_squared() < 0.000001:
		return weapon_mount.transform
	forward = forward.normalized()
	var barrel := (forward * cos(PISTOL_LOW_PITCH) + Vector3.DOWN * sin(PISTOL_LOW_PITCH)).normalized()
	var low := Transform3D(Basis.looking_at(barrel, forward), Vector3.ZERO)
	var saved := weapon_mount.transform
	weapon_mount.transform = low
	var wrist := Grip.wrist_target(skeleton, weapon_mount, "Right")
	weapon_mount.transform = saved
	low.origin = skeleton.get_bone_global_pose(hand).origin - wrist
	return low

## World point the barrel should point at; inactive while sprinting/reloading.
func set_aim_target(point: Vector3, active: bool) -> void:
	aim_target = point
	aim_active = active

func animate(delta: float, move_amount: float, running: bool, crouched: bool, _aiming: bool, airborne: bool, reloading_now: bool, _movement_direction: Vector2 = Vector2(0, -1), planar_velocity: Vector3 = Vector3.ZERO) -> void:
	if not ready_ok:
		return
	aim_weight = move_toward(aim_weight, 1.0 if aim_active else 0.0, delta * 7.0)
	_showcase_aim_weight = move_toward(_showcase_aim_weight, 1.0 if showcase_aim else 0.0, delta * 5.0)
	_showcase_kick = move_toward(_showcase_kick, 0.0, delta * SHOWCASE_KICK_RETURN)
	_last_delta = delta
	_update_air_state(airborne, planar_velocity.y)
	_update_reload(reloading_now)
	_update_pistol_low(delta)
	_update_stance(delta, running)
	# Andar de ré (referencial do corpo: frente = -Z): o passo da locomoção limpa roda para trás.
	_clean_backward = planar_velocity.z > 0.35 * Vector2(planar_velocity.x, planar_velocity.z).length()
	_aim_hip_target = 0.0 # _play_unarmed liga de novo se ainda andar de lado
	_airborne = airborne
	_planar_speed = Vector2(planar_velocity.x, planar_velocity.z).length()
	prone_weight = move_toward(prone_weight, 1.0 if prone_requested and not airborne else 0.0, delta * 3.0)
	crouch_weight = move_toward(crouch_weight, 1.0 if crouched and not airborne and prone_weight < 0.01 and not prone_requested else 0.0, delta * 6.0)
	unarmed_weight = move_toward(unarmed_weight, 0.0 if _body_armed() else 1.0, delta * 6.0)
	_update_run_carry(delta)
	animation_player.advance(delta)
	var moving := move_amount > 0.08 and not airborne
	locomotion_active = moving
	_move_amount = move_amount if moving else 0.0
	_update_armed_legs(moving, running, planar_velocity)
	_update_idle_fidget(moving)
	if current_clip in ["punch", "elbow_punch"] and animation_player.is_playing():
		_apply_crouch()
		_update_weapon_mount()
		_apply_shield()
		_place_shield()
		_update_backpack()
		return
	if current_clip in ["punch", "elbow_punch"] and not animation_player.is_playing():
		current_clip = ""
	if current_clip == "run_to_stop" and animation_player.is_playing() and not moving:
		_finish_pose()
		return
	# No ar andando: o passo que vinha (corrida/sprint) continua por baixo da
	# camada do pulo. Antes "parado no ar" trocava para o freio (run_to_stop) ou
	# o idle e o corpo endireitava de uma vez na decolagem.
	if airborne and _planar_speed > 1.0 and _is_stride_clip(current_clip) and swim_weight <= 0.01 and prone_weight <= 0.5:
		# Quase parado: os braços ficam perto da pose da decolagem (a toda velocidade
		# pareciam correr no ar). No chão _play_clip volta ao ritmo amortecido.
		animation_player.speed_scale = lerpf(animation_player.speed_scale, AIR_STRIDE_RATE, minf(1.0, delta * 10.0))
		_finish_pose()
		return
	var clip := "idle_with_rifle"
	swim_weight = move_toward(swim_weight, 1.0 if swim_requested else 0.0, delta * 3.5)
	_swim_move = _damp(_swim_move, clampf(move_amount, 0.0, 1.0) if swim_requested else 0.0, 4.0)
	if swim_weight > 0.01:
		# Nadando: pernas e braços são feitos na pose (_apply_swim); o clipe só
		# dá a base solta do corpo. Crawl andando, mais rápido quanto mais rápido.
		_swim_time += delta * lerpf(2.4, 4.6, _swim_move)
		_play_clip("idle_unarmed" if animation_player.has_animation("idle_unarmed") else "idle_with_rifle", 1.0)
		_finish_pose()
		return
	if prone_weight > 0.5:
		# Deitado: pernas paradas do clipe; o rastejar é feito na pose.
		_crawl_time += delta * (6.0 * _move_amount)
		_play_clip("idle_with_rifle", 1.0)
		_finish_pose()
		return
	if not _body_armed() or (showcase_ready and not moving):
		# Vitrine armada: corpo em pé e reto (idle sem arma); só os braços vão
		# para a arma (_showcase_ready_mount). O clipe armado é torto de frente.
		_play_unarmed(moving, running, planar_velocity)
		_finish_pose()
		return
	var speed := Vector2(planar_velocity.x, planar_velocity.z).length()
	# Armado para a frente rápido (o passo normal do jogo é 5 m/s): o andar com
	# fuzil cobre só ~1,6 m/s, então ali ele virava "marcha atlética" a 1,8× com
	# o pé escorregando ~40%. Acima de ARMED_JOG_SPEED usa a corrida com fuzil
	# (4,06 m/s medidos), no ritmo da velocidade real. De lado/de ré continua a
	# camada de pernas direcionais (_update_armed_legs) sobre o andar.
	var forward := absf(rad_to_deg(atan2(planar_velocity.x, -planar_velocity.z))) <= 35.0
	var jog_threshold := ARMED_JOG_SPEED - (ARMED_JOG_HYSTERESIS if current_clip == "run_in_place" else 0.0)
	var armed_jog := moving and forward and speed > jog_threshold and crouch_weight < 0.5
	if moving:
		# Agachado não corre: anda devagar com as pernas dobradas.
		clip = "run_in_place" if (running or armed_jog) and crouch_weight < 0.5 else "walk_with_rifle"
	elif current_clip == "run_in_place":
		clip = "run_to_stop"
	var gait_rate := 1.0
	if moving and clip == "run_in_place":
		gait_rate = clampf(speed / ARMED_RUN_GROUND_SPEED, 0.75, RUN_RATE_MAX)
	elif moving:
		gait_rate = clampf(speed / ARMED_WALK_GROUND_SPEED, 0.75, ARMED_WALK_RATE_MAX)
	_play_clip(clip, gait_rate)
	_finish_pose()

## Sem arma (estilo GTA): parado respira solto, devagar anda, normal trota e
## Shift corre. Cada ciclo toca na velocidade do chão medida no clipe, para o
## pé não deslizar (dentro dos limites de UNARMED_RATE_*).
func _play_unarmed(moving: bool, running: bool, planar_velocity: Vector3) -> void:
	var speed := Vector2(planar_velocity.x, planar_velocity.z).length()
	if not moving:
		# Stopping from a sprint plays the brake clip first (handled in animate()).
		_play_clip("run_to_stop" if current_clip in ["run_in_place", "sprint_unarmed"] else "idle_unarmed", 1.0)
		return
	# Movement angle in the character's frame (forward is -Z): 0 forward, +90 right.
	var angle := rad_to_deg(atan2(planar_velocity.x, -planar_velocity.z))
	_direction_sector = _pick_sector(angle)
	# Pistola pronta (corpo preso na mira): de lado/diagonal os clipes laterais
	# abrem as pernas num espacate. As pernas correm para a frente ou de ré e o
	# quadril vira para o movimento; a coluna volta o peito para a mira
	# (_apply_aim_hip_turn).
	if armed and (weapon_id == "pistol" or _stance_on()) and _direction_sector != 0:
		var backward := _direction_sector in [3, 4, 5]
		var hip_angle := angle - (signf(angle) * 180.0 if backward else 0.0)
		_aim_hip_target = deg_to_rad(clampf(hip_angle, -ARMED_LEGS_HIP_MAX, ARMED_LEGS_HIP_MAX))
		angle = 180.0 if backward else 0.0
		_direction_sector = 4 if backward else 0
	var suffix: String = DIRECTION_SUFFIXES[_direction_sector]
	# The sprint clip only runs forward; sideways/backward sprints jog that way.
	# Para a frente no passo normal (5 m/s) também corre: o trote tocava a
	# 1,45× (4,8 passos/s, frenético) e ainda escorregava.
	var run_threshold := ARMED_JOG_SPEED - (ARMED_JOG_HYSTERESIS if current_clip == "run_in_place" else 0.0)
	var fast_forward := speed > run_threshold and absf(angle) <= 35.0
	# Sem arma no Shift para a frente: o sprint de verdade (tronco inclinado,
	# braços bombeando) no lugar da corrida acelerada.
	var sprint_threshold := SPRINT_CLIP_SPEED - (0.5 if current_clip == "sprint_unarmed" else 0.0)
	if running and not armed and speed > sprint_threshold and absf(angle) <= 35.0 and crouch_weight < 0.5 and animation_player.has_animation("sprint_unarmed"):
		_play_clip("sprint_unarmed", clampf(speed / SPRINT_GROUND_SPEED, SPRINT_RATE_MIN, SPRINT_RATE_MAX))
		return
	if (running and absf(angle) <= 60.0 or fast_forward) and crouch_weight < 0.5:
		_play_clip("run_in_place", clampf(speed / ARMED_RUN_GROUND_SPEED, 0.75, RUN_RATE_MAX))
		return
	# Hysteresis so the gait does not flicker around the threshold.
	var jog_threshold := UNARMED_JOG_SPEED - (0.3 if current_clip.begins_with("jog_unarmed") else 0.0)
	var gait := "jog_unarmed" if speed > jog_threshold and crouch_weight < 0.5 else "walk_unarmed"
	var clip := gait + suffix
	if not animation_player.has_animation(clip):
		clip = gait
	var ground := float(animation_player.get_animation(clip).get_meta("ground_speed", 1.5))
	_play_cycle(clip, clampf(speed / maxf(ground, 0.1), UNARMED_RATE_MIN, UNARMED_RATE_MAX))

var _direction_sector := 0

## 45° sector for the movement angle, kept until the angle is clearly past it.
func _pick_sector(angle: float) -> int:
	var centre := _direction_sector * 45.0
	if absf(wrapf(angle - centre, -180.0, 180.0)) <= 22.5 + DIRECTION_HYSTERESIS:
		return _direction_sector
	return posmod(int(round(angle / 45.0)), 8)

## Switches between cycles of the same gait at the same phase of the step, so
## changing direction does not restart the stride (no foot pop).
func _play_cycle(clip: String, rate: float) -> void:
	if current_clip != clip:
		var same_gait := current_clip.get_slice("_", 0) == clip.get_slice("_", 0) and _has_natural_arms(current_clip) and current_clip != "idle_unarmed"
		var phase := 0.0
		if same_gait and animation_player.current_animation_length > 0.0:
			phase = animation_player.current_animation_position / animation_player.current_animation_length
		current_clip = clip
		animation_player.play(clip, 0.2)
		if same_gait:
			animation_player.seek(phase * animation_player.current_animation_length, false)
	# Ritmo amortecido: a velocidade real oscila (rampas, colisões) e o passo dava trancos.
	animation_player.speed_scale = lerpf(animation_player.speed_scale, rate, minf(1.0, _last_delta * CLIP_RATE_DAMP))

## Depois do clipe: agachar (pernas), arma nas mãos ou braços soltos.
func _finish_pose() -> void:
	# A right-handed archer presents the left shoulder to the target.
	_bow_stance = move_toward(_bow_stance, 1.0 if bow_active and bow_drawing else 0.0, _last_delta * 5.0)
	if is_instance_valid(_source_model):
		_source_model.rotation.y = model_yaw - deg_to_rad(65.0) * _bow_stance
	_advance_overlay()
	if swim_weight > 0.01:
		# Na água: nada de agachar, pé no chão ou arma/ferramenta na mão.
		_apply_swim()
		if is_instance_valid(bound_weapon):
			bound_weapon.visible = false
		if is_instance_valid(_tool_node):
			_tool_node.visible = false
		if is_instance_valid(_bow_model):
			_bow_model.visible = false
		_apply_shield()
		_update_backpack()
		return
	if clean_locomotion:
		_apply_clean_locomotion()
	else:
		_apply_armed_legs()
		_apply_aim_hip_turn()
	_apply_long_gun_low()
	# Correndo armado e mirando: tronco quase em pé (a corrida inclina para a
	# frente e a arma descia junto com o peito).
	if current_clip == "run_in_place" and aim_weight > 0.001:
		_limit_torso_lean(ARMED_LEGS_MAX_LEAN, aim_weight)
	if not clean_locomotion:
		_apply_air() # nos soldados o pulo vem do clipe da UAL (_apply_clean_locomotion)
		_apply_crouch() # e o agachar também # nos soldados o agachar vem dos clipes da UAL
	_apply_stand_pose()
	_apply_foot_ik()
	_apply_prone()
	_apply_body_dynamics()
	if bow_active and work_action.is_empty():
		_apply_bow_pose()
		_apply_shield()
		_update_backpack()
		return
	if not work_action.is_empty():
		_apply_work()
		_finish_shield_melee_grip()
		_apply_overlay()
		_apply_shield()
		_update_backpack()
		return
	# An action that uses the hands puts the gun away while it plays.
	var hands_busy := _overlay_arm_weight() > 0.3
	if is_instance_valid(bound_weapon):
		bound_weapon.visible = armed and not hands_busy
	# Pistola baixa: primeiro os braços soltos (como sem arma), depois a arma
	# vai para a mão direita onde ela ficou.
	var carry := armed and (weapon_id == "pistol" or _stance > 0.001 or _shield_in_hand())
	if not carry:
		_update_weapon_mount()
	# Correndo desarmado, o próprio clipe de corrida já balança os braços
	# naturalmente: só andando/parado os braços descem para o lado do corpo.
	var running_clip := _has_natural_arms(current_clip)
	_run_arms = move_toward(_run_arms, 1.0 if running_clip else 0.0, _last_delta * 5.0)
	if prone_weight > 0.01 and unarmed_weight > 0.01:
		_prone_arms(unarmed_weight)
	elif unarmed_weight * (1.0 - _run_arms) > 0.01:
		_relax_arms(unarmed_weight * (1.0 - _run_arms))
	if carry:
		_update_weapon_mount()
	if _stance > 0.001 and armed and is_instance_valid(bound_weapon) and not hands_busy:
		_apply_ual_stance()
	if not hands_busy:
		_apply_run_carry()
	_apply_shield()
	_apply_overlay()
	_finish_firearm_contact(hands_busy)
	_place_shield()
	_update_backpack()

var _firearm_last_wrist := Vector3.ZERO
var _firearm_last_wrist_valid := false

## O suporte troca de postura imediatamente; a mao leva a arma ate la.
## Limita o deslocamento fisico e resolve as palmas no mesmo suporte movel.
func _finish_firearm_contact(hands_busy: bool, advance: bool = true) -> void:
	if hands_busy or not armed or not is_instance_valid(bound_weapon):
		_firearm_last_wrist_valid = false
		return
	var hand := Grip._bone(skeleton, "RightHand")
	if hand < 0:
		return
	if _stance > 0.001 or _shield_in_hand():
		var desired := _stance_wrist("Right")
		if _firearm_last_wrist_valid:
			var next := _firearm_last_wrist.move_toward(desired, (3.0 * _last_delta if advance else 0.0))
			weapon_mount.position += next - desired
			if aim_active and aim_weight > 0.001:
				_aim_mount()
			# A mao de apoio alcanca o novo guarda-mao sem arrancar a arma do gatilho.
			_stance_hands(1.0, 0.0, false)
			if _shield_in_hand():
				_close_shield_fingers(hand, "Right", true)
	_firearm_last_wrist = skeleton.get_bone_global_pose(hand).origin
	_firearm_last_wrist_valid = true
# ------------------------------------------------------ dinâmica do corpo ---
# Camada por cima do clipe que dá peso ao movimento:
# - armado, nas curvas o tronco inclina para dentro (giro × velocidade);
#   desarmado quem inclina é o player.gd (turn_lean, o corpo todo);
# - ao acelerar o tronco vai um pouco para a frente, ao frear volta para trás;
# - mirando, a coluna divide a inclinação vertical da mira (cima/baixo) e a
#   cabeça completa o resto, então a arma não sobe só com os braços;
# - sem mirar, a cabeça acompanha de leve o ponto da mira.
# Tudo amortecido de forma independente do FPS (1 - exp(-k·dt)).
const BANK_MAX := 0.11 # rad de inclinação lateral nas curvas (só armado)
const BANK_GAIN := 0.035 # rad por (rad/s × m/s)
const ACCEL_LEAN_MAX := 0.09 # rad para a frente/trás
const ACCEL_LEAN_GAIN := 0.018 # rad por m/s²
const AIM_PITCH_MAX := deg_to_rad(55.0)
const SPINE_AIM_SHARE := [0.22, 0.24, 0.26] # Spine, Spine1, Spine2 (o resto vai para a cabeça e a arma)
const HEAD_LOOK_SHARE := 0.35
var _planar_speed := 0.0
var _last_yaw := 0.0
var _has_last_yaw := false
var _last_speed := 0.0
var _bank := 0.0
var _accel_lean := 0.0
var _aim_pitch := 0.0
var _look_weight := 0.0

func _damp(current: float, target: float, rate: float) -> float:
	return lerpf(current, target, 1.0 - exp(-rate * _last_delta))

func _apply_body_dynamics() -> void:
	if not is_inside_tree() or _last_delta <= 0.0:
		return
	var yaw := global_basis.get_euler().y
	var turn_rate := 0.0
	if _has_last_yaw:
		turn_rate = wrapf(yaw - _last_yaw, -PI, PI) / _last_delta
	_last_yaw = yaw
	_has_last_yaw = true
	var speed := _planar_speed
	var accel := (speed - _last_speed) / _last_delta
	_last_speed = speed
	var grounded := not _airborne and prone_weight < 0.01 and work_action.is_empty()
	# Unarmed, player.gd already rolls the whole avatar into turns (turn_lean):
	# the spine bank only covers the armed case, where the body follows the camera.
	var bank_target := clampf(turn_rate * speed * BANK_GAIN, -BANK_MAX, BANK_MAX) * (1.0 - unarmed_weight) if grounded else 0.0
	var lean_target := clampf(accel * ACCEL_LEAN_GAIN, -ACCEL_LEAN_MAX, ACCEL_LEAN_MAX) if grounded else 0.0
	_bank = _damp(_bank, bank_target, 6.0)
	_accel_lean = _damp(_accel_lean, lean_target, 4.0)
	# Aim pitch in skeleton space (model faces +Z, up +Y): positive = target above the chest.
	var chest := Grip._bone(skeleton, "Spine2")
	var pitch_target := 0.0
	var aiming := aim_weight > 0.001 and armed and grounded and current_clip not in ["punch", "elbow_punch"]
	var look_valid := aim_active and aim_target != Vector3.ZERO
	if look_valid and chest >= 0:
		var local_target := skeleton.to_local(aim_target) - skeleton.get_bone_global_pose(chest).origin
		var horizontal := Vector2(local_target.x, local_target.z).length()
		if horizontal > 0.3:
			pitch_target = clampf(atan2(local_target.y, horizontal), -AIM_PITCH_MAX, AIM_PITCH_MAX)
	_aim_pitch = _damp(_aim_pitch, pitch_target, 10.0)
	_look_weight = _damp(_look_weight, 1.0 if look_valid and grounded else 0.0, 4.0)
	var spine_bones := ["Spine", "Spine1", "Spine2"]
	for i in spine_bones.size():
		var bone := Grip._bone(skeleton, spine_bones[i])
		if bone < 0:
			continue
		# +X rotation tips the top forward; the model's forward axis is +Z.
		# Na postura da UAL a própria pose de cima/baixo inclina o tronco.
		var pitch := -_aim_pitch * float(SPINE_AIM_SHARE[i]) * aim_weight * (1.0 - _stance) if aiming else 0.0
		var forward_lean := _accel_lean / 3.0
		# Turning left (yaw grows) leans to the model's left (+X): about -Z by +bank.
		var roll := _bank / 3.0
		if absf(pitch + forward_lean) + absf(roll) < 0.0005:
			continue
		var turn := Basis(Vector3.FORWARD, roll) * Basis(Vector3.RIGHT, pitch + forward_lean)
		Grip._set_global_rotation(skeleton, bone, turn * skeleton.get_bone_global_pose(bone).basis)
	var head := Grip._bone(skeleton, "Head")
	if head >= 0 and _look_weight > 0.001:
		var spine_share := 0.72 * aim_weight if aiming else 0.0
		var head_pitch := -_aim_pitch * clampf(1.0 - spine_share, 0.0, 1.0) * HEAD_LOOK_SHARE * _look_weight
		Grip._set_global_rotation(skeleton, head, Basis(Vector3.RIGHT, head_pitch) * skeleton.get_bone_global_pose(head).basis)

# -------------------------------------------------------------- deitado ---
# Deitado de bruços: o quadril gira 90° (cabeça para a frente, rosto para o
# chão) e desce até o chão; o peito levanta apoiado nos cotovelos e a cabeça
# olha para a frente. Armado, a arma aponta para a mira e as mãos seguem a arma.
# Andando deitado, rasteja: o quadril balança e os joelhos dobram alternados.
const PRONE_HIPS_HEIGHT := 0.17
var prone_requested := false
var prone_weight := 0.0
var _crawl_time := 0.0

func set_prone(value: bool) -> void:
	prone_requested = value

func _apply_prone() -> void:
	if prone_weight <= 0.001:
		return
	var w := _ease_in_out(prone_weight)
	var hips := Grip._bone(skeleton, "Hips")
	if hips < 0:
		return
	var crawl := sin(_crawl_time) * _move_amount
	var hips_global := skeleton.get_bone_global_pose(hips)
	var turn := Basis(Vector3.RIGHT, PI * 0.5 * w) * Basis(Vector3.FORWARD, crawl * 0.12 * w)
	Grip._set_global_rotation(skeleton, hips, turn * hips_global.basis)
	# Quadril desce até o chão (no espaço do esqueleto, Y para cima).
	var hips_now := skeleton.get_bone_global_pose(hips).origin
	var drop := Vector3(0, (PRONE_HIPS_HEIGHT - hips_now.y) * w, 0)
	var parent := skeleton.get_bone_parent(hips)
	if parent >= 0:
		drop = skeleton.get_bone_global_pose(parent).basis.inverse() * drop
	skeleton.set_bone_pose_position(hips, skeleton.get_bone_pose_position(hips) + drop)
	# Coluna e cabeça levantam (girar em X negativo leva a frente para cima).
	for spec in [["Spine", -0.18], ["Spine1", -0.2], ["Spine2", -0.18], ["Neck", -0.25], ["Head", -0.3]]:
		var bone := Grip._bone(skeleton, spec[0])
		if bone >= 0:
			Grip._set_global_rotation(skeleton, bone, Basis(Vector3.RIGHT, float(spec[1]) * w) * skeleton.get_bone_global_pose(bone).basis)
	# Pernas esticadas para trás, um pouco abertas; ao rastejar, um joelho sobe de cada vez.
	for side in ["Left", "Right"]:
		var up_leg := Grip._bone(skeleton, side + "UpLeg")
		var leg := Grip._bone(skeleton, side + "Leg")
		var sign := -1.0 if side == "Left" else 1.0
		if up_leg >= 0:
			skeleton.set_bone_pose_rotation(up_leg, skeleton.get_bone_pose_rotation(up_leg).slerp(skeleton.get_bone_rest(up_leg).basis.get_rotation_quaternion(), w))
			var bend := maxf(0.0, crawl * sign) * 0.9 * w
			# Perna deitada aponta para trás (-Z): abrir = girar no eixo vertical.
			Grip._set_global_rotation(skeleton, up_leg, Basis(Vector3.UP, sign * (0.12 + bend * 0.5) * w) * skeleton.get_bone_global_pose(up_leg).basis)
		if leg >= 0:
			skeleton.set_bone_pose_rotation(leg, skeleton.get_bone_pose_rotation(leg).slerp(skeleton.get_bone_rest(leg).basis.get_rotation_quaternion(), w))
			var knee := maxf(0.0, crawl * sign) * 0.9 * w
			if knee > 0.001:
				Grip._set_global_rotation(skeleton, leg, Basis(Vector3.RIGHT, knee) * skeleton.get_bone_global_pose(leg).basis) # pé sobe

## Deitado sem arma: antebraços no chão à frente dos ombros (apoiado nos cotovelos).
func _prone_arms(weight: float) -> void:
	var chest := Grip._bone(skeleton, "Spine2")
	if chest < 0:
		return
	var torso := skeleton.get_bone_global_pose(chest).origin
	var crawl := sin(_crawl_time) * _move_amount
	for side in ["Left", "Right"]:
		var upper := Grip._bone(skeleton, side + "Arm")
		var hand := Grip._bone(skeleton, side + "Hand")
		if upper < 0 or hand < 0:
			continue
		var shoulder := skeleton.get_bone_global_pose(upper).origin
		var lateral := shoulder - torso
		lateral.y = 0.0
		lateral = lateral.normalized()
		var reach := 0.32 + (crawl if side == "Left" else -crawl) * 0.12
		var target := Vector3(shoulder.x, 0.08, shoulder.z) + Vector3(0, 0, reach) - lateral * 0.06
		var current := skeleton.get_bone_global_pose(hand).origin
		_two_bone_ik(upper, Grip._bone(skeleton, side + "ForeArm"), hand, current.lerp(target, weight * prone_weight), lateral * 0.6 + Vector3(0, -1, 0))

# ---------------------------------------------------------------- nadando ---
# Parado na água: corpo em pé, ombros na linha d'água, mãos "remando" de lado
# na frente do peito e pernas pedalando devagar (boiando).
# Nadando: crawl de verdade — corpo deitado quase na horizontal e rolando no
# próprio eixo para o lado do braço que puxa; cada braço passa pelas fases da
# braçada (entrada, deslize, pegada com cotovelo alto, puxada sob o peito,
# empurrada até a coxa, saída pelo cotovelo e recuperação por cima d'água com
# o cotovelo no alto), a palma virada para trás embaixo d'água; cabeça parada
# no meio, virando para respirar a cada ciclo; pernas em batida de crawl
# (6 batidas por ciclo, ponta do pé esticada).
# O player.gd mantém o corpo na superfície; aqui é só a pose.
const SWIM_TILT := 1.36 # rad: quanto o corpo deita no crawl (~78°)
const SWIM_HIPS_TREAD := 0.62 # altura do quadril boiando (a água fica ~1 m acima do pé)
const SWIM_HIPS_STROKE := 0.93 # no crawl o quadril sobe até perto da superfície
const SWIM_ROLL := 0.62 # rad: rolagem máxima do tronco para o lado do braço que puxa
const SWIM_BREATH := 1.0 # rad: quanto a cabeça vira para respirar
# Caminho da mão no crawl, relativo ao ombro, em comprimentos de braço (a
# altura conta da linha média dos ombros, que não sobe nem desce com a rolagem):
# [fase 0..1, mão (frente, baixo, fora), cotovelo aponta (frente, cima, fora), palma (frente, cima, fora)].
# Recuperação ~35% do ciclo (rápida, por cima), parte submersa ~65%.
const CRAWL_KEYS := [
	[0.00, Vector3(0.78, 0.16, 0.10), Vector3(0.0, 0.5, 1.0), Vector3(0.25, -1.0, 0.15)], # entrada: ponta dos dedos na frente do ombro
	[0.13, Vector3(0.96, 0.38, 0.04), Vector3(0.0, 0.4, 1.0), Vector3(0.0, -1.0, 0.0)], # deslize: braço todo esticado à frente, embaixo d'água
	[0.27, Vector3(0.50, 0.70, 0.20), Vector3(0.1, 1.0, 0.8), Vector3(-0.85, -0.5, 0.0)], # pegada: antebraço na vertical, cotovelo alto
	[0.42, Vector3(0.04, 0.76, -0.12), Vector3(-0.1, 0.8, 1.0), Vector3(-1.0, -0.15, 0.15)], # puxada: mão por baixo do peito, perto do meio
	[0.56, Vector3(-0.78, 0.46, 0.14), Vector3(-0.4, 0.9, 0.5), Vector3(-1.0, 0.35, 0.1)], # empurrada: mão passa o quadril até a coxa
	[0.64, Vector3(-0.80, 0.14, 0.24), Vector3(-0.3, 1.0, 0.4), Vector3(-0.2, 0.3, -1.0)], # saída: cotovelo sai primeiro, palma para a coxa
	[0.80, Vector3(-0.14, -0.10, 0.36), Vector3(0.0, 1.0, 0.5), Vector3(-0.5, 0.0, -1.0)], # recuperação: cotovelo no alto, mão solta rente à água
	[0.92, Vector3(0.42, -0.06, 0.22), Vector3(0.15, 1.0, 0.6), Vector3(0.1, -0.6, -0.8)], # mão passa perto da cabeça, vai entrar
]
var swim_requested := false
var swim_weight := 0.0
var _swim_move := 0.0
var _swim_time := 0.0

func set_swimming(value: bool) -> void:
	swim_requested = value

## Gira um osso no espaço do esqueleto (também o Hips, que não tem pai).
func _rotate_bone_global(bone: int, rotation: Basis) -> void:
	if bone < 0:
		return
	if skeleton.get_bone_parent(bone) < 0:
		skeleton.set_bone_pose_rotation(bone, (rotation * skeleton.get_bone_pose(bone).basis).orthonormalized().get_rotation_quaternion())
		return
	Grip._set_global_rotation(skeleton, bone, rotation * skeleton.get_bone_global_pose(bone).basis)

## Ponto da braçada na fase p (0..1): [mão, cotovelo, palma] interpolados
## pelas chaves de CRAWL_KEYS (curva suave na mão, linear no resto).
func _crawl_sample(p: float) -> Array:
	var count := CRAWL_KEYS.size()
	var i := count - 1
	for k in count:
		if float(CRAWL_KEYS[k][0]) > p:
			i = k - 1
			break
	var a: Array = CRAWL_KEYS[i]
	var b: Array = CRAWL_KEYS[(i + 1) % count]
	var pre: Array = CRAWL_KEYS[(i - 1 + count) % count]
	var post: Array = CRAWL_KEYS[(i + 2) % count]
	var ta := float(a[0])
	var tb := float(b[0]) + (1.0 if i + 1 >= count else 0.0)
	var tpre := float(pre[0]) - (1.0 if i - 1 < 0 else 0.0)
	var tpost := float(post[0]) + (1.0 if i + 2 >= count else 0.0)
	var u := (p - ta) / maxf(tb - ta, 0.0001)
	var hand: Vector3 = (a[1] as Vector3).cubic_interpolate_in_time(b[1], pre[1], post[1], u, tb - ta, tpre - ta, tpost - ta)
	var s := _ease_in_out(u)
	return [hand, (a[2] as Vector3).lerp(b[2], s), (a[3] as Vector3).lerp(b[3], s)]

func _apply_swim() -> void:
	var hips := Grip._bone(skeleton, "Hips")
	var chest := Grip._bone(skeleton, "Spine2")
	var right_arm := Grip._bone(skeleton, "RightArm")
	if hips < 0 or chest < 0 or right_arm < 0:
		return
	var w := _ease_in_out(swim_weight)
	var stroke := _ease_in_out(_swim_move) # 0 boiando, 1 crawl
	var t := _swim_time
	var up := Vector3.UP
	var forward := Vector3(0, 0, 1)
	var side_sign := signf(skeleton.get_bone_global_pose(right_arm).origin.x)
	var right := Vector3(side_sign, 0, 0)
	# Fase da braçada do braço direito (o esquerdo vai meio ciclo atrás).
	var p_right := fposmod(t / TAU, 1.0)
	# Rolagem no eixo do corpo: mais para o lado do braço que está puxando
	# (ombro dele afunda, o do braço que volta sobe e sai d'água).
	var roll_amount := cos(TAU * (p_right - 0.40)) * SWIM_ROLL * stroke * w # + = ombro direito para baixo
	var roll := -side_sign * roll_amount # ângulo no eixo do corpo (em pé = Y)
	var bob := sin(t * 2.0) * 0.03 * (1.0 - stroke)
	# Corpo: deita para a frente (eixo lateral) e o quadril rola só parte do
	# que o peito rola.
	var tilt := Basis(Vector3.RIGHT, SWIM_TILT * stroke * w)
	_rotate_bone_global(hips, tilt * Basis(Vector3.UP, roll * 0.55))
	var body_axis := (tilt * Vector3.UP).normalized() # da bacia para a cabeça
	var hips_now := skeleton.get_bone_global_pose(hips).origin
	var target_y := lerpf(SWIM_HIPS_TREAD, SWIM_HIPS_STROKE, stroke) + bob
	var drop := Vector3(0, (target_y - hips_now.y) * w, 0)
	var parent := skeleton.get_bone_parent(hips)
	if parent >= 0:
		drop = skeleton.get_bone_global_pose(parent).basis.inverse() * drop
	skeleton.set_bone_pose_position(hips, skeleton.get_bone_pose_position(hips) + drop)
	# Respiração: a cada ciclo o rosto vira para o lado do braço direito
	# enquanto ele sai e volta por cima (boca na linha d'água), e volta ao meio
	# antes da mão entrar.
	var breath := clampf(1.0 - absf(p_right - 0.74) / 0.2, 0.0, 1.0)
	breath = _ease_in_out(breath) * SWIM_BREATH * stroke * w
	# Coluna: o peito rola o resto; pescoço e cabeça desfazem a rolagem (a
	# cabeça fica parada olhando para a frente/baixo) e viram só para respirar.
	for spec in [["Spine", -0.06, 0.15], ["Spine1", -0.07, 0.15], ["Spine2", -0.05, 0.15], ["Neck", -0.14, -0.45], ["Head", -0.16, -0.4]]:
		var bone := Grip._bone(skeleton, spec[0])
		if bone < 0:
			continue
		var twist := roll * float(spec[2])
		if spec[0] in ["Neck", "Head"]:
			twist += side_sign * breath * 0.5
		_rotate_bone_global(bone, Basis(body_axis, twist) * Basis(Vector3.RIGHT, float(spec[1]) * stroke * w))
	var lateral_axis := (tilt * Vector3.RIGHT).normalized()
	# Pernas: batida de crawl saindo do quadril, joelho só um pouco dobrado no
	# começo da descida, ponta do pé esticada; boiando, pedalam dobradas.
	for side in ["Left", "Right"]:
		var up_leg := Grip._bone(skeleton, side + "UpLeg")
		var leg := Grip._bone(skeleton, side + "Leg")
		var foot := Grip._bone(skeleton, side + "Foot")
		var phase := 0.0 if side == "Left" else PI
		var k := t * 3.0 + phase # 3 batidas por perna em cada ciclo de braço
		if up_leg >= 0:
			skeleton.set_bone_pose_rotation(up_leg, skeleton.get_bone_pose_rotation(up_leg).slerp(skeleton.get_bone_rest(up_leg).basis.get_rotation_quaternion(), w))
			var kick := -0.07 + sin(k) * 0.16 # pés quase sempre embaixo d'água
			var pedal := -0.5 + sin(t * 1.6 + phase) * 0.3
			_rotate_bone_global(up_leg, Basis(lateral_axis, lerpf(pedal, kick, stroke) * w))
		if leg >= 0:
			skeleton.set_bone_pose_rotation(leg, skeleton.get_bone_pose_rotation(leg).slerp(skeleton.get_bone_rest(leg).basis.get_rotation_quaternion(), w))
			var whip := pow(maxf(0.0, sin(k - 0.5)), 1.5) # dobra no alto, estica ao descer
			var knee := lerpf(1.0 + sin(t * 1.6 + phase + 0.8) * 0.35, 0.06 + whip * 0.36, stroke)
			_rotate_bone_global(leg, Basis(lateral_axis, knee * w))
		if foot >= 0:
			skeleton.set_bone_pose_rotation(foot, skeleton.get_bone_pose_rotation(foot).slerp(skeleton.get_bone_rest(foot).basis.get_rotation_quaternion(), w))
			var point := lerpf(0.35, 0.95 + sin(k - 1.0) * 0.12, stroke)
			_rotate_bone_global(foot, Basis(lateral_axis, point * w))
	# Braços: no crawl cada mão segue o caminho de CRAWL_KEYS ao lado do ombro;
	# boiando, as mãos varrem de um lado para o outro na frente do peito.
	var left_arm := Grip._bone(skeleton, "LeftArm")
	var shoulders_y := skeleton.get_bone_global_pose(right_arm).origin.y
	if left_arm >= 0:
		shoulders_y = (shoulders_y + skeleton.get_bone_global_pose(left_arm).origin.y) * 0.5
	for side in ["Left", "Right"]:
		var upper := Grip._bone(skeleton, side + "Arm")
		var fore := Grip._bone(skeleton, side + "ForeArm")
		var hand := Grip._bone(skeleton, side + "Hand")
		if upper < 0 or fore < 0 or hand < 0:
			continue
		var lateral := right if side == "Right" else -right
		var shoulder := skeleton.get_bone_global_pose(upper).origin
		var arm_length := skeleton.get_bone_rest(fore).origin.length() + skeleton.get_bone_rest(hand).origin.length()
		var p := p_right if side == "Right" else fposmod(p_right + 0.5, 1.0)
		var sample := _crawl_sample(p)
		var path: Vector3 = sample[0]
		var elbow: Vector3 = sample[1]
		var palm: Vector3 = sample[2]
		var pull := Vector3(shoulder.x, shoulders_y, shoulder.z) + (forward * path.x - up * path.y + lateral * path.z) * arm_length
		var scull := shoulder + forward * 0.32 - up * 0.3 + lateral * (0.2 + 0.12 * sin(t * 1.6 + (0.0 if side == "Right" else PI)))
		var target := scull.lerp(pull, stroke)
		var crawl_pole := forward * elbow.x + up * elbow.y + lateral * elbow.z
		var pole := (lateral * 0.6 - up * 0.2 - forward * 0.2).lerp(crawl_pole.normalized(), stroke)
		var current := skeleton.get_bone_global_pose(hand).origin
		_two_bone_ik(upper, fore, hand, current.lerp(target, w), pole)
		skeleton.set_bone_pose_rotation(hand, skeleton.get_bone_pose_rotation(hand).slerp(skeleton.get_bone_rest(hand).basis.get_rotation_quaternion(), w))
		if stroke * w > 0.01:
			_orient_swim_hand(side, fore, hand, (forward * palm.x + up * palm.y + lateral * palm.z).normalized(), stroke * w)

## Mão do crawl: dedos seguem o antebraço (punho um pouco dobrado para o lado
## da palma, como quem "pega" a água) e a palma aponta para `palm`.
func _orient_swim_hand(side: String, fore: int, hand: int, palm: Vector3, weight: float) -> void:
	var middle := Grip._bone(skeleton, side + "HandMiddle1")
	if middle < 0:
		return
	var hand_pose := skeleton.get_bone_global_pose(hand)
	var forearm_dir := (hand_pose.origin - skeleton.get_bone_global_pose(fore).origin).normalized()
	# Eixos da mão no espaço do osso: dedos (até o dedo médio) e palma (na
	# pose de descanso em T a palma fica para baixo).
	var fingers_local := skeleton.get_bone_rest(middle).origin.normalized()
	var palm_local := skeleton.get_bone_global_rest(hand).basis.orthonormalized().inverse() * Vector3.DOWN
	palm_local = (palm_local - fingers_local * palm_local.dot(fingers_local)).normalized()
	var fingers := (forearm_dir + palm * 0.2).normalized()
	var palm_dir := palm - fingers * palm.dot(fingers)
	if palm_dir.length_squared() < 0.0001 or palm_local.length_squared() < 0.0001:
		return
	palm_dir = palm_dir.normalized()
	var want := Basis(fingers, palm_dir, fingers.cross(palm_dir)) * Basis(fingers_local, palm_local, fingers_local.cross(palm_local)).inverse()
	var now := hand_pose.basis.orthonormalized()
	Grip._set_global_rotation(skeleton, hand, Basis(now.get_rotation_quaternion().slerp(want.get_rotation_quaternion(), weight)))

# ------------------------------------------------- trabalho (machado etc.) ---
# Golpes com as duas mãos no cabo: levanta devagar por cima do ombro direito e
# desce rápido na frente (machado na árvore); "pry" é um golpe mais baixo
# (pé de cabra na pedra ou no carro). As mãos seguem o cabo por IK.
const WORK_CYCLE := 0.95
# Golpe de arma branca (Q): "swing" arma atrás do ombro direito e varre de lado
# na frente do corpo, uma vez só (SWING_CYCLE segundos), girando o tronco.
const SWING_CYCLE := 0.55
const COMBO_WINDOW_MS := 1300
var _swing_count := 0
var _last_swing_ms := -100000

## Segundo golpe do combo (de volta, da esquerda para a direita).
func _swing_mirrored() -> bool:
	return _swing_count % 2 == 1
var work_action := ""
var work_tool := ""
var _last_delta := 1.0 / 60.0
var _work_time := 0.0
var _tool_node: Node3D

const BowVisual = preload("res://scripts/weapons/bow_visual.gd")
var bow_active := false
var bow_drawing := false
var bow_charge := 0.0
var bow_target := Vector3.ZERO
var _bow_model: Node3D
var _bow_stance := 0.0

func set_bow_state(active: bool, charge: float, drawing: bool, target: Vector3) -> void:
	bow_active = active
	bow_drawing = drawing
	bow_charge = clampf(charge, 0.0, 1.0)
	bow_target = target
	if active and skeleton != null and not is_instance_valid(_bow_model):
		_bow_model = BowVisual.new()
		skeleton.add_child(_bow_model)
	if is_instance_valid(_bow_model):
		_bow_model.visible = active and work_action.is_empty()
	if is_instance_valid(_tool_node):
		_tool_node.visible = not work_action.is_empty()
	if active and work_action.is_empty():
		if is_instance_valid(bound_weapon):
			bound_weapon.visible = false
		if is_instance_valid(_tool_node):
			_tool_node.visible = false

func bow_arrow_origin() -> Vector3:
	if is_instance_valid(_bow_model):
		return _bow_model.call("arrow_origin")
	return global_position + Vector3.UP * 1.35

## Carrying reuses the unarmed gait exactly. Only fingers close on the handle.
func _bow_carry_arms() -> void:
	var natural := _has_natural_arms(current_clip)
	_run_arms = move_toward(_run_arms, 1.0 if natural else 0.0, _last_delta * 5.0)
	if prone_weight > 0.01 and unarmed_weight > 0.01:
		_prone_arms(unarmed_weight)
	elif unarmed_weight * (1.0 - _run_arms) > 0.01:
		_relax_arms(unarmed_weight * (1.0 - _run_arms))

func _bow_in_animated_hand() -> Transform3D:
	var hand := Grip._bone(skeleton, "LeftHand")
	var middle := Grip._bone(skeleton, "LeftHandMiddle1")
	var index := Grip._bone(skeleton, "LeftHandIndex1")
	var pinky := Grip._bone(skeleton, "LeftHandPinky1")
	var wrist := skeleton.get_bone_global_pose(hand)
	var fingers := skeleton.get_bone_rest(middle).origin.normalized()
	var across := skeleton.get_bone_rest(index).origin - skeleton.get_bone_rest(pinky).origin
	var hinge := (across - fingers * across.dot(fingers)).normalized()
	var y := (wrist.basis * hinge).normalized()
	var z := (wrist.basis * fingers).normalized()
	var x := y.cross(z).normalized()
	var palm := (wrist.basis * hinge.cross(fingers)).normalized()
	var contact := wrist.origin + wrist.basis * skeleton.get_bone_rest(middle).origin + palm * STAFF_GRIP_RADIUS
	var metre_scale := 1.0 / skeleton.global_basis.get_scale().y
	# Finger articulation never changes wrist, elbow, or shoulder animation.
	for finger in ["Index", "Middle", "Ring", "Pinky", "Thumb"]:
		for segment in range(1, 4):
			var bone := Grip._bone(skeleton, "LeftHand" + finger + str(segment))
			if bone < 0:
				continue
			var angle: float = [1.0, 1.15, 0.8][segment - 1]
			var rotation := Quaternion(hinge, angle)
			if finger == "Thumb":
				angle = [0.35, 0.6, 0.5][segment - 1]
				rotation = Quaternion(hinge, angle)
				if segment == 1:
					rotation = Quaternion(hinge.cross(fingers).normalized(), -0.75) * rotation
			skeleton.set_bone_pose_rotation(bone, rotation)
	return Transform3D(Basis(x, y, z).scaled(Vector3.ONE * metre_scale), contact)

func _apply_bow_pose() -> void:
	var chest := Grip._bone(skeleton, "Spine2")
	var arm := Grip._bone(skeleton, "RightArm")
	var left_arm := Grip._bone(skeleton, "LeftArm")
	var head := Grip._bone(skeleton, "Head")
	if chest < 0 or arm < 0 or head < 0 or left_arm < 0 or not is_instance_valid(_bow_model):
		return
	_bow_carry_arms()
	var carry_transform := _bow_in_animated_hand()
	_bow_model.call("set_nocked", bow_drawing or _bow_stance > 0.02)
	if _bow_stance <= 0.001:
		_bow_model.transform = carry_transform
		_bow_model.call("set_draw", 0.0)
		return
	# Keep the approved full-draw solver, blending from the animated arms.
	var natural_rotations := {}
	for side in ["Left", "Right"]:
		for part in ["Arm", "ForeArm", "Hand"]:
			var bone := Grip._bone(skeleton, side + part)
			natural_rotations[bone] = skeleton.get_bone_pose_rotation(bone)
	var right := Vector3(signf(skeleton.get_bone_global_pose(arm).origin.x), 0, 0)
	var forward := Vector3(0, 0, 1)
	var head_pos := skeleton.get_bone_global_pose(head).origin
	var direction := (skeleton.to_local(bow_target) - head_pos).normalized() if bow_drawing else (forward - Vector3.UP * 0.22).normalized()
	var across := Vector3.UP.cross(direction).normalized()
	var up := direction.cross(across).normalized()
	var anchor := head_pos - across * 0.08 + direction * 0.06 + up * 0.035
	var head_turn := clampf(atan2(direction.x, direction.z), -1.3, 1.3) * _bow_stance
	Grip._set_global_rotation(skeleton, head, Basis(Vector3.UP, head_turn) * skeleton.get_bone_global_pose(head).basis)
	var scale_m := 1.0 / skeleton.global_basis.get_scale().y
	var shoulder := skeleton.get_bone_global_pose(left_arm).origin
	var fore := Grip._bone(skeleton, "LeftForeArm")
	var hand := Grip._bone(skeleton, "LeftHand")
	var reach := (skeleton.get_bone_rest(fore).origin.length() + skeleton.get_bone_rest(hand).origin.length()) * 0.96
	var offset := anchor - shoulder
	var along := offset.dot(direction)
	var full_pull := clampf(-along + sqrt(maxf(0.0, along * along - offset.length_squared() + reach * reach)), 0.50, 0.78)
	var aimed_grip := anchor + direction * full_pull - up * 0.035
	var aim_transform := Transform3D(Basis(across, up, direction).scaled(Vector3.ONE * scale_m), aimed_grip)
	_bow_model.transform = carry_transform.interpolate_with(aim_transform, _bow_stance)
	_bow_model.call("set_draw", bow_charge, full_pull / scale_m)
	var pull := lerpf(0.12 * scale_m, full_pull, bow_charge)
	var string_hand := aimed_grip - direction * pull + up * 0.035
	_grip_on_staff("Left", aimed_grip, up, right, -right * 0.35 - up * 0.4)
	_grip_on_staff("Right", string_hand, up, direction, right * 0.8 - direction * 0.5 + up * 0.2)
	if _bow_stance < 1.0:
		for bone in natural_rotations:
			var original: Quaternion = natural_rotations[bone]
			skeleton.set_bone_pose_rotation(bone, original.slerp(skeleton.get_bone_pose_rotation(bone), _bow_stance))

## Acts sent over the network that play a UAL2 clip once instead of a tool loop.
const OVERLAY_ACTS := {"open": "open", "harvest": "harvest", "consume": "consume"}
var _overlay_act := ""

func set_action(act: String, tool: String) -> void:
	if OVERLAY_ACTS.has(act):
		if act != _overlay_act:
			_overlay_act = act
			play_action(OVERLAY_ACTS[act])
		act = ""
		tool = ""
	else:
		_overlay_act = ""
	if act == work_action and tool == work_tool:
		return
	if is_instance_valid(_gathering_audio):
		_gathering_audio.call("set_action", act)
	if act == "swing":
		# Golpes seguidos alternam o lado (ida e volta); uma pausa recomeça.
		var now := Time.get_ticks_msec()
		_swing_count = _swing_count + 1 if now - _last_swing_ms < COMBO_WINDOW_MS else 0
		_last_swing_ms = now
	work_action = act
	work_tool = tool
	if not act.is_empty():
		# Work owns the hands until the gathering channel ends.
		_overlay_name = ""
		_overlay_weight = 0.0
		if current_clip in ["punch", "elbow_punch"]:
			current_clip = ""
	if is_instance_valid(_bow_model):
		_bow_model.visible = bow_active and act.is_empty()
	_work_time = 0.0
	if _tool_node != null:
		_tool_node.queue_free()
		_tool_node = null
	if is_instance_valid(bound_weapon):
		bound_weapon.visible = act.is_empty() and armed
	if not act.is_empty() and ToolModel.has(tool) and skeleton != null:
		_tool_node = ToolModel.build(tool)
		skeleton.add_child(_tool_node)

func _ease_in_out(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)

func _apply_work() -> void:
	var hips := Grip._bone(skeleton, "Hips")
	var chest := Grip._bone(skeleton, "Spine2")
	var spine := Grip._bone(skeleton, "Spine")
	var right_arm := Grip._bone(skeleton, "RightArm")
	if hips < 0 or chest < 0 or right_arm < 0:
		return
	_work_time += _last_delta
	if is_instance_valid(_tool_node):
		_tool_node.visible = true # volta a aparecer ao sair da água
	if is_instance_valid(_gathering_audio):
		_gathering_audio.call("tick_work", _work_time, WORK_CYCLE)
	var right := Vector3(signf(skeleton.get_bone_global_pose(right_arm).origin.x), 0, 0)
	var family := tool_family(work_tool)
	if work_action == "fish":
		var hand := skeleton.get_bone_global_pose(chest).origin + Vector3(0.16, -0.18, 0.4)
		var axis := Vector3(0, 0.65, 0.76).normalized()
		_grip_on_staff("Right", hand, axis, Vector3.RIGHT, Vector3(0.6, -0.4, 0))
		_grip_on_staff("Left", hand - axis * 0.13, axis, Vector3.LEFT, Vector3(-0.6, -0.4, 0))
		_place_tool(axis, Vector3.RIGHT, hand - axis * 0.2)
		return
	if work_action == "hold":
		_apply_hold(chest, right_arm)
		return
	if work_action == "swing":
		match family:
			"axe", "pick":
				_apply_heavy_attack(family, chest, spine, right)
			"knife":
				# Combo da faca: estocada, depois um corte de volta.
				if _swing_mirrored():
					_apply_slash(chest, spine, right, true)
				else:
					_apply_stab(chest, spine, right)
			"machete":
				_apply_slash(chest, spine, right, _swing_mirrored())
			"spear":
				_apply_thrust(chest, spine, right)
			_:
				_apply_swing(chest, spine, right_arm)
		return
	# Trabalho em loop (WORK_CYCLE): 0–50% prepara devagar, 50–64% golpe
	# acelerando, 64–100% tranco do impacto e volta um pouco.
	var t := fmod(_work_time, WORK_CYCLE) / WORK_CYCLE
	var p: Dictionary = WORK_STROKES["mine" if work_action == "pry" and family == "pick" else ("chop" if work_action == "chop" else "pry")]
	var raised := float(p["raised"])
	var struck := float(p["struck"])
	var theta := 0.0
	var impact := 0.0 # 0 preparando → 1 no impacto
	if t < 0.5:
		var k := _ease_in_out(t / 0.5)
		theta = lerpf(struck - 0.25, raised, k)
		impact = 0.0
	elif t < 0.64:
		var k := (t - 0.5) / 0.14
		theta = lerpf(raised, struck, k * k)
		impact = k * k
	else:
		var k := (t - 0.64) / 0.36
		# Tranco: a ferramenta para no alvo, quica um pouco e vai voltando.
		theta = struck - 0.08 * sin(PI * minf(k * 3.0, 1.0)) - 0.25 * _ease_in_out(k)
		impact = 1.0 - _ease_in_out(k)
	_stroke_two_hands(p, theta, impact, chest, spine, right)

## Como cada ferramenta é usada: "axe" e "pick" com as duas mãos, "knife" e
## "machete" com uma mão, "spear" estocando; o resto (bastões) varre de lado.
static func tool_family(tool: String) -> String:
	if tool in ["axe", "improvised_axe", "stone_axe", "iron_axe"]:
		return "axe"
	if tool in ["stone_pick", "iron_pick"]:
		return "pick"
	if tool in ["stone_knife", "iron_knife"]:
		return "knife"
	if tool == "machete":
		return "machete"
	if tool == "wood_spear":
		return "spear"
	return "blunt"

# Golpes de trabalho com as duas mãos no cabo, num plano inclinado por `tilt`
# (0 = de cima para baixo; ~1.3 = quase de lado). `theta` gira o cabo nesse
# plano: negativo = para trás do ombro direito, ~1.6 = apontando para a frente.
#  chop: machadada lateral no tronco, vindo do ombro direito para a cintura;
#  mine: picareta levantada acima da cabeça, desce na pedra com os joelhos dobrados;
#  pry: pé de cabra baixo (pedra/carro).
const WORK_STROKES := {
	"chop": {"tilt_raised": 0.8, "tilt_struck": 1.3, "raised": -0.75, "struck": 1.62,
		"reach_raised": 0.30, "reach_struck": 0.47, "twist_raised": 0.55, "twist_struck": -0.2,
		"lean": 0.15, "dip": 0.22, "pivot_up": -0.2},
	"mine": {"tilt_raised": 0.12, "tilt_struck": 0.05, "raised": -0.35, "struck": 2.5,
		"reach_raised": 0.30, "reach_struck": 0.5, "twist_raised": 0.15, "twist_struck": 0.0,
		"lean": 0.45, "dip": 0.42, "pivot_up": 0.02},
	"pry": {"tilt_raised": 0.0, "tilt_struck": 0.0, "raised": 0.7, "struck": 2.5,
		"reach_raised": 0.28, "reach_struck": 0.46, "twist_raised": 0.0, "twist_struck": 0.0,
		"lean": 0.3, "dip": 0.1, "pivot_up": 0.02},
}
var _work_dip := 0.0 # joelhos dobrando no golpe (somado ao agachar no quadro seguinte)

## Corpo + mãos + ferramenta para um golpe de duas mãos. `impact` 0..1 dá o
## peso do corpo: tronco inclina, gira para a esquerda e os joelhos dobram.
func _stroke_two_hands(p: Dictionary, theta: float, impact: float, chest: int, spine: int, right: Vector3) -> void:
	var up := Vector3.UP
	var forward := Vector3(0, 0, 1) # frente do modelo no espaço do esqueleto
	var raised := float(p["raised"])
	var struck := float(p["struck"])
	var progress := clampf((theta - raised) / (struck - raised), 0.0, 1.0)
	var tilt := lerpf(float(p["tilt_raised"]), float(p["tilt_struck"]), progress)
	var twist := lerpf(float(p["twist_raised"]), float(p["twist_struck"]), progress)
	_work_dip = float(p["dip"]) * impact
	_turn_spine(spine, twist * signf(right.x), float(p["lean"]) * maxf(impact, progress * 0.5))
	var torso := skeleton.get_bone_global_pose(chest).origin
	var pivot := torso + right * 0.12 + up * float(p["pivot_up"]) + forward * 0.14
	var a := (up * cos(tilt) + right * sin(tilt)).normalized()
	var h := (a * cos(theta) + forward * sin(theta)).normalized()
	var swing := (-a * sin(theta) + forward * cos(theta)).normalized()
	# No alto as mãos ficam junto ao ombro; no impacto os braços esticam.
	var reach := lerpf(float(p["reach_raised"]), float(p["reach_struck"]), progress)
	var right_hand := pivot + h * reach
	var left_hand := pivot + h * (reach - 0.17)
	for spec in [["Right", right_hand, right], ["Left", left_hand, -right]]:
		var pole: Vector3 = (spec[2] as Vector3) * 0.6 - forward * 0.3 - up * 0.4
		_grip_on_staff(spec[0], spec[1], h, -swing, pole)
	_place_tool(h, -swing, pivot + h * (reach - 0.24))

## Gira o tronco (Spine) em volta do eixo vertical e inclina para a frente.
func _turn_spine(spine: int, yaw: float, lean: float) -> void:
	if spine < 0:
		return
	var basis := skeleton.get_bone_global_pose(spine).basis
	Grip._set_global_rotation(skeleton, spine, Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, lean) * basis)

## Ferramenta com o cabo em `axis` (base em `base`) e a lâmina/ponta virada para `edge`.
func _place_tool(axis: Vector3, edge: Vector3, base: Vector3) -> void:
	if _tool_node == null:
		return
	var y := axis.normalized()
	var z := -(edge - y * edge.dot(y)).normalized()
	if z.length_squared() < 0.01:
		z = Vector3(0, 0, 1)
	var x := y.cross(z).normalized()
	_tool_node.transform = Transform3D(Basis(x, y, z), base)

## Mão esquerda em guarda na frente do peito (golpes de uma mão).
func _left_guard(torso: Vector3, right: Vector3, amount: float) -> void:
	var up := Vector3.UP
	var forward := Vector3(0, 0, 1)
	var target := torso - right * 0.14 + forward * lerpf(0.22, 0.3, amount) - up * lerpf(0.12, 0.05, amount)
	var hand := Grip._bone(skeleton, "LeftHand")
	_two_bone_ik(Grip._bone(skeleton, "LeftArm"), Grip._bone(skeleton, "LeftForeArm"), hand, target, -right * 0.6 - up * 0.5)
	if hand >= 0:
		skeleton.set_bone_pose_rotation(hand, skeleton.get_bone_rest(hand).basis.get_rotation_quaternion())

## Machadada de ataque (machado/picareta no Q): um golpe só, diagonal de cima do
## ombro direito até a altura da cintura do alvo; picareta mais de cima para baixo.
func _apply_heavy_attack(family: String, chest: int, spine: int, right: Vector3) -> void:
	var t := clampf(_work_time / SWING_CYCLE, 0.0, 1.0)
	var p := {"tilt_raised": 0.75, "tilt_struck": 0.95, "raised": -0.8, "struck": 1.95,
		"reach_raised": 0.3, "reach_struck": 0.48, "twist_raised": 0.5, "twist_struck": -0.35,
		"lean": 0.25, "dip": 0.2, "pivot_up": 0.0}
	if family == "pick":
		p = {"tilt_raised": 0.2, "tilt_struck": 0.1, "raised": -0.4, "struck": 2.1,
			"reach_raised": 0.3, "reach_struck": 0.5, "twist_raised": 0.2, "twist_struck": -0.05,
			"lean": 0.35, "dip": 0.25, "pivot_up": 0.02}
	var rest := 1.2 # cabo apontando para a frente/baixo antes e depois do golpe
	var theta := 0.0
	var impact := 0.0
	if t < 0.4:
		theta = lerpf(rest, float(p["raised"]), _ease_in_out(t / 0.4))
	elif t < 0.58:
		var k := (t - 0.4) / 0.18
		theta = lerpf(float(p["raised"]), float(p["struck"]), k * k)
		impact = k * k
	else:
		var k := (t - 0.58) / 0.42
		theta = lerpf(float(p["struck"]), rest + 0.3, _ease_in_out(k))
		impact = 1.0 - _ease_in_out(k)
	_stroke_two_hands(p, theta, impact, chest, spine, right)

## Facada: puxa a faca para o quadril direito, estoca reto para a frente na
## altura do peito (o ombro vai junto) e volta para a guarda.
func _apply_stab(chest: int, spine: int, right: Vector3) -> void:
	var t := clampf(_work_time / SWING_CYCLE, 0.0, 1.0)
	var up := Vector3.UP
	var forward := Vector3(0, 0, 1)
	var draw := 0.0 # 0 guarda, -1 puxada, 1 estocada
	if t < 0.3:
		draw = -_ease_in_out(t / 0.3)
	elif t < 0.48:
		var k := (t - 0.3) / 0.18
		draw = lerpf(-1.0, 1.0, k * k * (3.0 - 2.0 * k))
	else:
		draw = 1.0 - _ease_in_out((t - 0.48) / 0.52)
	var thrust := maxf(draw, 0.0)
	var back := maxf(-draw, 0.0)
	_work_dip = 0.15 * thrust
	_turn_spine(spine, (0.3 * back - 0.35 * thrust) * signf(right.x), 0.2 * thrust)
	var torso := skeleton.get_bone_global_pose(chest).origin
	var hand_pos := torso + right * lerpf(0.2, 0.06, thrust) + right * 0.04 * back \
		+ forward * (0.26 + 0.32 * thrust - 0.18 * back) - up * (0.12 + 0.08 * back - 0.04 * thrust)
	var axis := (forward + up * 0.08 - right * 0.1 * thrust).normalized()
	_grip_on_staff("Right", hand_pos, axis, -up, right * 0.6 - up * 0.5 - forward * 0.2)
	_left_guard(torso, right, thrust)
	_place_tool(axis, up, hand_pos - axis * 0.08)

## Golpe de facão com uma mão: lâmina sobe por cima do ombro direito e corta
## em diagonal até a frente do quadril esquerdo. `backhand` (2º golpe do
## combo): sobe pelo ombro esquerdo e corta de volta para a direita.
func _apply_slash(chest: int, spine: int, right: Vector3, backhand: bool = false) -> void:
	var t := clampf(_work_time / SWING_CYCLE, 0.0, 1.0)
	var up := Vector3.UP
	var forward := Vector3(0, 0, 1)
	var raised := -0.5
	var struck := 2.3
	var rest := 1.3
	var side := -right if backhand else right # lado de onde o golpe vem
	var theta := 0.0
	var impact := 0.0
	if t < 0.35:
		theta = lerpf(rest, raised, _ease_in_out(t / 0.35))
	elif t < 0.55:
		var k := (t - 0.35) / 0.2
		theta = lerpf(raised, struck, k * k)
		impact = k * k
	else:
		var k := (t - 0.55) / 0.45
		theta = lerpf(struck, rest, _ease_in_out(k))
		impact = 1.0 - _ease_in_out(k)
	var progress := clampf((theta - raised) / (struck - raised), 0.0, 1.0)
	_work_dip = 0.14 * impact
	_turn_spine(spine, lerpf(0.45, -0.4, progress) * signf(side.x), 0.22 * impact)
	var torso := skeleton.get_bone_global_pose(chest).origin
	# De volta a mão cruza o corpo: parte do ombro esquerdo, mais perto do peito.
	var shoulder := torso + side * (0.12 if backhand else 0.2) + up * 0.08
	var tilt := 0.8
	var a := (up * cos(tilt) + side * sin(tilt)).normalized()
	var h := (a * cos(theta) + forward * sin(theta)).normalized()
	var swing := (-a * sin(theta) + forward * cos(theta)).normalized()
	var hand_pos := shoulder + h * lerpf(0.36, 0.5, progress) + forward * (0.16 if backhand else 0.1)
	var pole := right * 0.6 - up * (0.1 if backhand else 0.4) - forward * 0.2
	_grip_on_staff("Right", hand_pos, h, -swing, pole)
	_left_guard(torso, right, impact)
	_place_tool(h, swing, hand_pos - h * 0.1)

## Estocada de lança com as duas mãos: lança deitada na altura do peito, mão
## direita atrás e esquerda na frente; recua, avança o corpo e estoca.
func _apply_thrust(chest: int, spine: int, right: Vector3) -> void:
	var t := clampf(_work_time / SWING_CYCLE, 0.0, 1.0)
	var up := Vector3.UP
	var forward := Vector3(0, 0, 1)
	var draw := 0.0
	if t < 0.32:
		draw = -_ease_in_out(t / 0.32)
	elif t < 0.5:
		var k := (t - 0.32) / 0.18
		draw = lerpf(-1.0, 1.0, k * k * (3.0 - 2.0 * k))
	else:
		draw = 1.0 - _ease_in_out((t - 0.5) / 0.5)
	var thrust := maxf(draw, 0.0)
	var back := maxf(-draw, 0.0)
	_work_dip = 0.25 * thrust
	_turn_spine(spine, (0.25 * back - 0.15 * thrust) * signf(right.x), 0.28 * thrust - 0.05 * back)
	var torso := skeleton.get_bone_global_pose(chest).origin
	# Mãos perto do corpo para os dois braços alcançarem o cabo; a lança anda
	# para a frente com o tronco e os braços na estocada.
	# 2º golpe do combo: estocada alta (na altura da cabeça do alvo).
	var high := 1.0 if _swing_mirrored() else 0.0
	var axis := (forward + up * (0.12 * high - 0.03) - right * 0.06).normalized()
	var base := torso + right * 0.14 - up * (0.13 - 0.1 * high) + forward * (-0.5 + 0.32 * thrust - 0.12 * back)
	var right_hand := base + axis * 0.3
	var left_hand := base + axis * 0.6
	_grip_on_staff("Right", right_hand, axis, -up, right * 0.6 - up * 0.5)
	_grip_on_staff("Left", left_hand, axis, -up, -right * 0.6 - up * 0.5)
	_place_tool(axis, up, base)

## Carregando a arma branca ("hold"): pronta para usar, afastada do corpo — as
## duas mãos no cabo à frente da cintura e a cabeça da ferramenta apontando
## para a frente e para cima, longe do rosto (visível da câmera de ombro).
func _apply_hold(chest: int, right_arm: int) -> void:
	var up := Vector3.UP
	var forward := Vector3(0, 0, 1)
	var right := Vector3(signf(skeleton.get_bone_global_pose(right_arm).origin.x), 0, 0)
	# Respira (sobe e desce devagar) e balança com o passo: a arma não fica
	# congelada no ar enquanto o corpo anda.
	var step := sin(_work_time * 7.5)
	var sway := up * (sin(_work_time * 1.8) * 0.012 + absf(step) * 0.025 * _move_amount) \
		+ right * step * 0.018 * _move_amount
	var torso := skeleton.get_bone_global_pose(chest).origin + sway
	var family := tool_family(work_tool)
	if family in ["knife", "machete"]:
		# Uma mão só: braço meio esticado à frente do quadril direito, lâmina
		# apontando para a frente e um pouco para cima.
		var hand_pos := torso + right * 0.22 - up * 0.30 + forward * 0.32
		var blade := (forward * 0.9 + up * 0.25 + right * 0.1).normalized()
		_grip_on_staff("Right", hand_pos, blade, -right, right * 0.6 - forward * 0.2 - up * 0.4)
		if family == "knife":
			_left_guard(torso, right, 0.0) # faca: mão esquerda em guarda na frente do peito
		_place_tool(blade, -up, hand_pos - blade * 0.08)
		return
	if family == "spear":
		# Lança deitada ao lado do quadril direito, ponta para a frente e um
		# pouco para cima; mão direita atrás, esquerda adiante no cabo.
		var axis := (forward + up * 0.2 - right * 0.05).normalized()
		var base := torso + right * 0.16 - up * 0.34 - forward * 0.3
		_grip_on_staff("Right", base + axis * 0.3, axis, -up, right * 0.6 - up * 0.5)
		_grip_on_staff("Left", base + axis * 0.62, axis, -up, -right * 0.6 - up * 0.5)
		_place_tool(axis, up, base)
		return
	var h := (forward * 0.7 + up * 0.62 - right * 0.12).normalized()
	var right_hand := torso + right * 0.13 - up * 0.30 + forward * 0.30
	var left_hand := right_hand + h * 0.2
	for spec in [["Right", right_hand, right], ["Left", left_hand, -right]]:
		var pole: Vector3 = (spec[2] as Vector3) * 0.6 - forward * 0.2 - up * 0.5
		_grip_on_staff(spec[0], spec[1], h, forward, pole)
	if _tool_node != null:
		var y := h
		var z := (forward - h * forward.dot(h)).normalized()
		var x := y.cross(z).normalized()
		_tool_node.transform = Transform3D(Basis(x, y, z), right_hand - h * 0.1)

## Mão fechada no cabo: o meio da palma fica em `grip_point` (no eixo do
## cabo), os dedos dão a volta no cabo partindo de `fingers_dir` (só a parte
## perpendicular ao cabo vale) e o indicador aponta para a ponta da arma.
const STAFF_GRIP_RADIUS := 0.035 # do eixo do cabo até a palma (raio da empunhadura + palma)

var _work_right_grip := Vector3.ZERO

func _grip_on_staff(side: String, grip_point: Vector3, axis: Vector3, fingers_dir: Vector3, pole: Vector3) -> void:
	if side == "Right":
		_work_right_grip = grip_point
	var upper := Grip._bone(skeleton, side + "Arm")
	var lower := Grip._bone(skeleton, side + "ForeArm")
	var hand := Grip._bone(skeleton, side + "Hand")
	var middle := Grip._bone(skeleton, side + "HandMiddle1")
	var index := Grip._bone(skeleton, side + "HandIndex1")
	var pinky := Grip._bone(skeleton, side + "HandPinky1")
	if hand < 0 or middle < 0 or index < 0 or pinky < 0:
		_two_bone_ik(upper, lower, hand, grip_point, pole)
		return
	var rest_fingers := skeleton.get_bone_rest(middle).origin.normalized()
	var rest_across := skeleton.get_bone_rest(index).origin - skeleton.get_bone_rest(pinky).origin
	var rest_x := (rest_across - rest_fingers * rest_across.dot(rest_fingers)).normalized()
	var rest_frame := Basis(rest_x, rest_fingers, rest_x.cross(rest_fingers).normalized())
	var fingers := (fingers_dir - axis * fingers_dir.dot(axis)).normalized()
	var x := (axis - fingers * axis.dot(fingers)).normalized()
	var hand_basis := Basis(x, fingers, x.cross(fingers).normalized()) * rest_frame.inverse()
	# Lado da palma: para onde os dedos dobram ao fechar (Grip._close_fingers gira
	# em volta do eixo indicador–mindinho). O cabo fica desse lado, a um raio da
	# palma, para os dedos fecharem em volta dele (e não na frente dele).
	var hinge := (rest_across - rest_fingers * rest_across.dot(rest_fingers)).normalized()
	var palm_side := (hand_basis * hinge.cross(rest_fingers)).normalized()
	# Pegada de força: o eixo do cabo passa na linha dos nós dos dedos, um raio
	# para o lado da palma; os dedos saem dali e dão a volta no cabo.
	var knuckles := hand_basis * skeleton.get_bone_rest(middle).origin
	var wrist := grip_point - knuckles - palm_side * STAFF_GRIP_RADIUS
	_two_bone_ik(upper, lower, hand, wrist, pole)
	Grip._set_global_rotation(skeleton, hand, hand_basis)
	# Todos os dedos fechados no cabo (o indicador também: não é gatilho).
	for finger in ["Index", "Middle", "Ring", "Pinky", "Thumb"]:
		for segment in range(1, 4):
			var bone := Grip._bone(skeleton, side + "Hand" + finger + str(segment))
			if bone < 0:
				continue
			var angle: float = [1.0, 1.15, 0.8][segment - 1]
			var rotation := Quaternion(hinge, angle)
			if finger == "Thumb":
				# Polegar por cima dos dedos, do outro lado do cabo.
				angle = [0.35, 0.6, 0.5][segment - 1]
				rotation = Quaternion(hinge, angle)
				if segment == 1:
					rotation = Quaternion(hinge.cross(rest_fingers).normalized(), -0.75) * rotation
			skeleton.set_bone_pose_rotation(bone, rotation)

## Golpe lateral com as duas mãos: 0–35% arma para trás do ombro direito,
## 35–60% varre rápido da direita para a esquerda na altura do peito,
## 60–100% termina o movimento do outro lado e relaxa.
func _apply_swing(chest: int, spine: int, right_arm: int) -> void:
	var t := clampf(_work_time / SWING_CYCLE, 0.0, 1.0)
	var wind := 1.45 # ângulo da arma para o lado direito (radianos, a partir da frente)
	var follow := -1.3
	var a := 0.0
	var lift := 0.0
	var impact := 0.0 # 0..1, pico no meio da varrida: peso do corpo
	if t < 0.32:
		# Preparação: arma vai para trás do ombro e sobe um pouco.
		var k := _ease_in_out(t / 0.32)
		a = lerpf(0.35, wind, k)
		lift = 0.5 * k
	elif t < 0.56:
		# Varrida rápida, acelerando no começo e chegando com força.
		var k := (t - 0.32) / 0.24
		a = lerpf(wind, follow, k * k * (3.0 - 2.0 * k))
		lift = lerpf(0.5, 0.0, k)
		impact = sin(PI * k)
	else:
		# Termina o movimento do outro lado e volta para a guarda.
		var k := _ease_in_out((t - 0.56) / 0.44)
		a = lerpf(follow, 0.35, k * k)
		lift = lerpf(0.0, -0.1, k)
	# 2º golpe do combo: o mesmo arco de volta (da esquerda para a direita).
	if _swing_mirrored():
		a = -a
	var up := Vector3.UP
	var forward := Vector3(0, 0, 1)
	var right := Vector3(signf(skeleton.get_bone_global_pose(right_arm).origin.x), 0, 0)
	# O tronco gira junto com o golpe e inclina no impacto; os joelhos cedem.
	_work_dip = 0.14 * impact
	_turn_spine(spine, a * 0.4 * signf(right.x), 0.16 * impact)
	var torso := skeleton.get_bone_global_pose(chest).origin
	var pivot := torso + forward * (0.16 + 0.06 * impact) + up * 0.02
	var h := (forward * cos(a) + right * sin(a) + up * lift).normalized()
	var right_hand := pivot + h * 0.40
	var left_hand := pivot + h * 0.27
	for spec in [["Right", right_hand, right], ["Left", left_hand, -right]]:
		# As duas mãos fechadas no cabo (clava, bastão, pé de cabra...).
		var pole: Vector3 = (spec[2] as Vector3) * 0.6 - forward * 0.3 - up * 0.5
		_grip_on_staff(spec[0], spec[1], h, up, pole)
	if _tool_node != null:
		var y := h
		var z := y.cross(up).normalized()
		if z.length_squared() < 0.01:
			z = forward
		var x := y.cross(z).normalized()
		_tool_node.transform = Transform3D(Basis(x, y, z), left_hand - h * 0.12)

# -------------------------------------------------------------- mochila ---
## Mochila nas costas (Sobrevivência): "" tira. Tamanho e cor pelo tipo.
# --------------------------------------------------------------- escudo ---
# Escudo no braço esquerdo (escudo tático / de madeira). Dois jeitos:
# - carregando: braço solto ao lado do corpo, punho na mão, face para fora;
# - em guarda (segurar botão de defesa): antebraço na frente do peito, face para a frente
#   cobrindo do quadril aos olhos (no tático o visor fica na linha dos olhos).
# A arma de fogo continua na mão direita (uma mão só). Some nadando, deitado,
# com o arco, trabalhando com ferramenta ou numa ação que usa as duas mãos.
const ShieldModel = preload("res://scripts/weapons/shield_model.gd")
const SHIELD_RAISE_RATE := 6.0
var shield_id := ""
var shield_raised := false
var shield_blocking := false # outros jogadores: o escudo segura tiros (corpo na camada LAYER_SHIELD)
var shield_weight := 0.0 # 0 carregando, 1 em guarda
var _shield: Node3D
var _shield_hand_offset := Transform3D.IDENTITY # escudo em relação à mão esquerda (após o IK)
var _shield_posed := false

## `id` vazio tira o escudo. `raised` = guarda alta enquanto segura o botão de defesa.
func set_shield(id: String, raised: bool, blocking: bool = false) -> void:
	if not ShieldModel.is_shield(id):
		id = ""
	shield_raised = raised and not id.is_empty()
	if id == shield_id and blocking == shield_blocking:
		return
	shield_id = id
	shield_blocking = blocking
	if _shield != null:
		if _shield.get_parent() != null:
			_shield.get_parent().remove_child(_shield)
		_shield.queue_free()
		_shield = null

func _shield_work_compatible() -> bool:
	return work_action.is_empty() or (work_action in ["hold", "swing"] and tool_family(work_tool) != "spear")

func _shield_in_hand() -> bool:
	return not shield_id.is_empty() and swim_weight <= 0.01 and prone_weight <= 0.5 and not bow_active and _shield_work_compatible() and _overlay_arm_weight() <= 0.3

func _apply_shield() -> void:
	_shield_posed = false
	if shield_id.is_empty() or skeleton == null:
		return
	if _shield == null:
		_shield = ShieldModel.build(shield_id, shield_blocking)
		skeleton.add_child(_shield)
	var hidden := swim_weight > 0.01 or prone_weight > 0.5 or bow_active or not _shield_work_compatible() or _overlay_arm_weight() > 0.3
	_shield.visible = not hidden
	_set_shield_blocking(not hidden)
	shield_weight = move_toward(shield_weight, 1.0 if shield_raised and not hidden else 0.0, _last_delta * SHIELD_RAISE_RATE)
	if hidden:
		return
	var chest := Grip._bone(skeleton, "Spine2")
	var left_arm := Grip._bone(skeleton, "LeftArm")
	var right_arm := Grip._bone(skeleton, "RightArm")
	var hand := Grip._bone(skeleton, "LeftHand")
	if chest < 0 or left_arm < 0 or right_arm < 0 or hand < 0:
		return
	var up := Vector3.UP
	var forward := Vector3(0, 0, 1) # frente do modelo no espaço do esqueleto
	var right := Vector3(signf(skeleton.get_bone_global_pose(right_arm).origin.x), 0, 0)
	var left := -right
	var torso := skeleton.get_bone_global_pose(chest).origin
	var shoulder := skeleton.get_bone_global_pose(left_arm).origin
	# Carregando: mão ao lado da coxa, escudo de pé com a face para fora.
	var step := sin(animation_player.current_animation_position * 7.5) * 0.02 * _move_amount # segue o passo
	var carry_grip := shoulder + left * 0.06 - up * 0.57 + forward * (0.07 + step)
	var carry_basis := _shield_frame(up, (left * 0.9 + forward * 0.3).normalized())
	# Guarda: punho na frente do peito; o tático desce um pouco (visor nos olhos).
	var drop := 0.14 if shield_id == "tactical_shield" else 0.06
	var guard_grip := torso + left * 0.20 + forward * 0.36 - up * drop
	var guard_basis := _shield_frame((up - forward * 0.06).normalized(), (forward + left * 0.12).normalized())
	var w := _smooth(shield_weight)
	var grip := carry_grip.lerp(guard_grip, w)
	var basis := Basis(carry_basis.get_rotation_quaternion().slerp(guard_basis.get_rotation_quaternion(), w))
	# Indicador apontando para dentro (guarda) / para a frente (carregando).
	var flip := 1.0 if guard_basis.x.dot(right) >= 0.0 else -1.0
	var axis := basis.x * flip
	# A antiga direcao fixa dos dedos dobrava o punho ate 90 graus na guarda.
	# Cotovelo ao lado das costelas; dedos seguem o antebraco, nao a placa.
	var pole := (left * 0.25 + forward * 0.12 - up * 0.7).lerp(left * 0.15 - up * 0.8, w) + forward * sin(w * PI) * 0.8
	var fore := Grip._bone(skeleton, "LeftForeArm")
	# Remove a torcao residual da animacao/pegada de duas maos.
	for bone in [left_arm, fore, hand]:
		skeleton.set_bone_pose_rotation(bone, skeleton.get_bone_rest(bone).basis.get_rotation_quaternion())
	# Resolve somente o pulso; a orientacao da palma vem do antebraco depois.
	# Evita a singularidade de uma pegada de cajado durante a troca de lado.
	var wrist_target := grip - (grip - shoulder).normalized() * 0.10
	_two_bone_ik(left_arm, fore, hand, wrist_target, pole)
	var fingers := (skeleton.get_bone_global_pose(hand).origin - skeleton.get_bone_global_pose(fore).origin).normalized()
	# Finaliza pelo antebraco real, sem uma segunda IK puxando o punho de volta.
	# A placa acompanha a palma durante a subida em vez de exigir punho torcido.
	axis = basis.x * flip - fingers * (basis.x * flip).dot(fingers)
	if axis.length_squared() < 0.0001:
		axis = basis.y.cross(fingers) * flip
	axis = axis.normalized()
	var middle := Grip._bone(skeleton, "LeftHandMiddle1")
	var index := Grip._bone(skeleton, "LeftHandIndex1")
	var pinky := Grip._bone(skeleton, "LeftHandPinky1")
	var rest_fingers := skeleton.get_bone_rest(middle).origin.normalized()
	var across := skeleton.get_bone_rest(index).origin - skeleton.get_bone_rest(pinky).origin
	var hinge := (across - rest_fingers * across.dot(rest_fingers)).normalized()
	var rest_frame := Basis(hinge, rest_fingers, hinge.cross(rest_fingers).normalized())
	var hand_basis := Basis(axis, fingers, axis.cross(fingers).normalized()) * rest_frame.inverse()
	Grip._set_global_rotation(skeleton, hand, hand_basis)
	var face := (basis.z - axis * basis.z.dot(axis)).normalized()
	basis = Basis(axis * flip, face.cross(axis * flip).normalized(), face)
	_close_shield_fingers(hand)
	# O cabo passa dentro da mao fechada, entre os nos e a ultima falange.
	# O deslocamento de palma do cajado deixava o cabo acima do punho fechado.
	var fingertip := Grip._bone(skeleton, "LeftHandMiddle3")
	grip = (skeleton.get_bone_global_pose(middle).origin + skeleton.get_bone_global_pose(fingertip).origin) * 0.5
	var shield_xform := Transform3D(basis, grip)
	_shield_hand_offset = skeleton.get_bone_global_pose(hand).affine_inverse() * shield_xform
	_shield.transform = shield_xform
	_shield_posed = true

## Com a outra mao no escudo, o cabo acompanha o punho alinhado ao antebraco.
## Mantem o arco do golpe e o ponto segurado no cabo, sem torcer a mao para ele.
func _finish_shield_melee_grip() -> void:
	if not _shield_in_hand() or not is_instance_valid(_tool_node):
		return
	var hand := Grip._bone(skeleton, "RightHand")
	var fore := Grip._bone(skeleton, "RightForeArm")
	var middle := Grip._bone(skeleton, "RightHandMiddle1")
	var index := Grip._bone(skeleton, "RightHandIndex1")
	var pinky := Grip._bone(skeleton, "RightHandPinky1")
	var wrist := skeleton.get_bone_global_pose(hand).origin
	var fingers := (wrist - skeleton.get_bone_global_pose(fore).origin).normalized()
	var old_axis := _tool_node.transform.basis.y.normalized()
	var axis := old_axis - fingers * old_axis.dot(fingers)
	if axis.length_squared() < 0.01:
		axis = Vector3.UP - fingers * Vector3.UP.dot(fingers)
	if axis.length_squared() < 0.0001:
		axis = Vector3.RIGHT - fingers * Vector3.RIGHT.dot(fingers)
	axis = axis.normalized()
	var rest_fingers := skeleton.get_bone_rest(middle).origin.normalized()
	var across := skeleton.get_bone_rest(index).origin - skeleton.get_bone_rest(pinky).origin
	var hinge := (across - rest_fingers * across.dot(rest_fingers)).normalized()
	var rest_frame := Basis(hinge, rest_fingers, hinge.cross(rest_fingers).normalized())
	var basis := Basis(axis, fingers, axis.cross(fingers).normalized()) * rest_frame.inverse()
	Grip._set_global_rotation(skeleton, hand, basis)
	_close_shield_fingers(hand, "Right")
	var grip := wrist + basis * skeleton.get_bone_rest(middle).origin + axis.cross(fingers).normalized() * STAFF_GRIP_RADIUS
	var turn := Basis(Quaternion(old_axis, axis))
	_tool_node.transform = Transform3D(turn * _tool_node.transform.basis, grip + turn * (_tool_node.position - _work_right_grip))

## Cada falange possui seu proprio referencial local no rig importado.
## Converte o eixo da palma para esse referencial e preserva a rotacao de rest.
func _close_shield_fingers(hand: int, side: String = "Left", trigger: bool = false) -> void:
	var finger_clip := "pistol_aim_neutral" if trigger else "idle_shield"
	if ual_clips.has(finger_clip):
		var data: Array = ual_clips[finger_clip]
		var clip: Animation = data[0]
		for track in data[1]:
			var bone: int = track[1]
			var suffix := String(skeleton.get_bone_name(bone)).trim_prefix(bone_prefix)
			if track[2] == Animation.TYPE_ROTATION_3D and suffix.begins_with(side + "Hand") and suffix != side + "Hand":
				skeleton.set_bone_pose_rotation(bone, clip.rotation_track_interpolate(track[0], 0.08))
		return
	var middle := Grip._bone(skeleton, side + "HandMiddle1")
	var index := Grip._bone(skeleton, side + "HandIndex1")
	var pinky := Grip._bone(skeleton, side + "HandPinky1")
	var fingers := skeleton.get_bone_rest(middle).origin.normalized()
	var across := skeleton.get_bone_rest(index).origin - skeleton.get_bone_rest(pinky).origin
	var hinge := (across - fingers * across.dot(fingers)).normalized()
	var hand_rest := skeleton.get_bone_global_rest(hand).basis.orthonormalized()
	for finger in ["Index", "Middle", "Ring", "Pinky", "Thumb"]:
		for segment in range(1, 4):
			var bone := Grip._bone(skeleton, side + "Hand" + finger + str(segment))
			if bone < 0:
				continue
			var rest := skeleton.get_bone_rest(bone).basis.orthonormalized()
			var to_local := skeleton.get_bone_global_rest(bone).basis.orthonormalized().inverse() * hand_rest
			var angle: float = [1.0, 1.15, 0.8][segment - 1]
			if trigger and finger == "Index":
				angle = [0.12, 0.35, 0.3][segment - 1]
			var curl := Quaternion((to_local * hinge).normalized(), angle)
			if finger == "Thumb":
				angle = [0.35, 0.6, 0.5][segment - 1]
				curl = Quaternion((to_local * hinge).normalized(), angle)
				if segment == 1:
					curl = Quaternion((to_local * hinge.cross(fingers)).normalized(), -0.75) * curl
			skeleton.set_bone_pose_rotation(bone, (rest.get_rotation_quaternion() * curl).normalized())
## Depois das ações por cima (overlay): o escudo acompanha a mão de verdade.
func _place_shield() -> void:
	if not _shield_posed or _shield == null:
		return
	var hand := Grip._bone(skeleton, "LeftHand")
	if hand >= 0:
		_shield.transform = skeleton.get_bone_global_pose(hand) * _shield_hand_offset

func _set_shield_blocking(on: bool) -> void:
	var body := _shield.get_node_or_null("ShieldBody") as StaticBody3D
	if body != null:
		body.collision_layer = ShieldModel.HitboxScript.LAYER_SHIELD if on else 0

## Base do escudo: Z = face (para onde aponta), Y = para cima.
static func _shield_frame(up_hint: Vector3, face: Vector3) -> Basis:
	var z := face.normalized()
	var y := (up_hint - z * up_hint.dot(z)).normalized()
	return Basis(y.cross(z).normalized(), y, z)

const BACKPACK_LOOK := {
	"school_bag": [Vector3(0.30, 0.38, 0.14), Color("#2f5d8a")],
	"sack_bag": [Vector3(0.32, 0.34, 0.16), Color("#8a7a5a")],
	"backpack": [Vector3(0.36, 0.50, 0.20), Color("#4b5a32")],
}
var backpack_id := ""
var _backpack: Node3D

func set_backpack(item_id: String) -> void:
	if item_id == backpack_id or skeleton == null:
		return
	backpack_id = item_id
	if _backpack != null:
		_backpack.queue_free()
		_backpack = null
	if not BACKPACK_LOOK.has(item_id):
		return
	var look: Array = BACKPACK_LOOK[item_id]
	_backpack = BackpackModel.build(item_id, look[0], look[1])
	skeleton.add_child(_backpack)
	_update_backpack()

func _update_backpack() -> void:
	if _backpack == null:
		return
	var hips := Grip._bone(skeleton, "Hips")
	var left := Grip._bone(skeleton, "LeftArm")
	var right := Grip._bone(skeleton, "RightArm")
	if hips < 0 or left < 0 or right < 0:
		return
	# Plano das costas pelos ombros e quadril: a mochila fica chapada nas costas
	# mesmo com o peito torcido da pose de fuzil ou inclinado ao agachar.
	var l := skeleton.get_bone_global_pose(left).origin
	var r := skeleton.get_bone_global_pose(right).origin
	var shoulders := (l + r) * 0.5
	var up := (shoulders - skeleton.get_bone_global_pose(hips).origin).normalized()
	var side := (l - r)
	side = (side - up * side.dot(up)).normalized()
	var back := side.cross(up).normalized()
	if back.dot(Vector3(0, 0, -1)) < 0.0:
		back = -back # costas = -Z no espaço do esqueleto (o modelo olha para +Z)
	side = up.cross(back).normalized()
	var basis := Basis(-side, up, -back) # base direita (x × y = z)
	_backpack.transform = Transform3D(basis, shoulders - up * 0.24 + back * 0.10)

# ------------------------------------------------------------- agachar ---
# Os clipes do Ch31 são todos em pé. Agachar é feito por cima: o quadril desce,
# as pernas dobram com IK (pés onde o clipe os pôs, joelhos para a frente) e o
# tronco inclina um pouco. As hitboxes seguem os ossos, então o alvo fica menor.
const CROUCH_DROP := 0.36 # fração do comprimento da perna
const CROUCH_LEAN := 0.32 # radianos de inclinação do tronco
var crouch_weight := 0.0
var unarmed_weight := 0.0
var _move_amount := 0.0
## Agachado e parado: o Crouch_Idle da UAL1 (pernas, quadril e tronco de
## verdade, com respiração) no lugar da descida por código. Andando agachado
## continua o código: o Crouch_Fwd anda a 0,45 m/s e o jogo a 2,7 m/s (o pé
## deslizaria). Desarmado vale o corpo todo; armado só as pernas.
const CROUCH_IDLE_RATE := 5.0 # 1/s para entrar/sair do clipe parado
## O Crouch_Idle curva muito o tronco (quadril girado para a frente): a coluna
## endireita até esta inclinação, perto do agachar antigo (CROUCH_LEAN).
const CROUCH_IDLE_MAX_LEAN := 0.35
var _crouch_idle_weight := 0.0
var _crouch_idle_time := 0.0

func _toe_heights() -> Dictionary:
	var out := {}
	for side in ["Left", "Right"]:
		var toe := Grip._bone(skeleton, side + "ToeBase")
		if toe >= 0:
			out[side] = skeleton.get_bone_global_pose(toe).origin.y
	return out

## Pés de volta ao chão depois de um clipe feito para outras proporções de
## perna (o Crouch_Idle deixava os dedos 6-8 cm no ar): o quadril desce até o
## pé mais baixo tocar o chão de antes e o outro pé desce por IK.
func _plant_toes(before: Dictionary) -> void:
	var after := _toe_heights()
	if before.size() < 2 or after.size() < 2:
		return
	var lift := {"Left": float(after["Left"]) - float(before["Left"]), "Right": float(after["Right"]) - float(before["Right"])}
	var common := minf(lift["Left"], lift["Right"])
	var hips := Grip._bone(skeleton, "Hips")
	if hips >= 0 and absf(common) > 0.002:
		var drop := Vector3(0, -common, 0)
		var parent := skeleton.get_bone_parent(hips)
		if parent >= 0:
			drop = skeleton.get_bone_global_pose(parent).basis.inverse() * drop
		skeleton.set_bone_pose_position(hips, skeleton.get_bone_pose_position(hips) + drop)
	for side in ["Left", "Right"]:
		var residual: float = lift[side] - common
		var foot := Grip._bone(skeleton, side + "Foot")
		if residual <= 0.005 or foot < 0:
			continue
		var pose := skeleton.get_bone_global_pose(foot)
		_leg_ik(side, pose.origin - Vector3(0, residual, 0), Vector3(0, 0, 1))
		Grip._set_global_rotation(skeleton, foot, pose.basis)

## Endireita a coluna (girando o osso Spine) até o tronco, do Spine ao
## pescoço, ficar no máximo `max_lean` rad fora da vertical.
func _limit_torso_lean(max_lean: float, weight: float) -> void:
	var spine := Grip._bone(skeleton, "Spine")
	var neck := Grip._bone(skeleton, "Neck")
	if spine < 0 or neck < 0 or weight <= 0.001:
		return
	var torso := skeleton.get_bone_global_pose(neck).origin - skeleton.get_bone_global_pose(spine).origin
	if torso.length_squared() < 0.000001:
		return
	torso = torso.normalized()
	var lean := torso.angle_to(Vector3.UP)
	if lean <= max_lean:
		return
	var axis := torso.cross(Vector3.UP)
	if axis.length_squared() < 0.000001:
		return
	var fix := Basis(axis.normalized(), (lean - max_lean) * weight)
	Grip._set_global_rotation(skeleton, spine, fix * skeleton.get_bone_global_pose(spine).basis)

func _apply_crouch() -> void:
	if work_action.is_empty():
		_work_dip = 0.0
	var still := crouch_weight if _move_amount < 0.08 and work_action.is_empty() and not _airborne else 0.0
	if not ual_clips.has("crouch_idle"):
		still = 0.0
	_crouch_idle_weight = move_toward(_crouch_idle_weight, still, _last_delta * CROUCH_IDLE_RATE)
	if _crouch_idle_weight > 0.001:
		var loop: Animation = ual_clips["crouch_idle"][0]
		_crouch_idle_time = fmod(_crouch_idle_time + _last_delta, loop.length)
		var mask := "full" if unarmed_weight > 0.5 and not aim_active else "legs"
		var toes_before := _toe_heights()
		_blend_ual("crouch_idle", _crouch_idle_time, _smooth(_crouch_idle_weight), mask)
		_plant_toes(toes_before)
		_limit_torso_lean(CROUCH_IDLE_MAX_LEAN, _smooth(_crouch_idle_weight))
	# A descida por código cobre o que o clipe parado não cobre (andando, golpes).
	var w := maxf(crouch_weight * (1.0 - _smooth(_crouch_idle_weight)), _work_dip)
	if w <= 0.001:
		return
	var hips := Grip._bone(skeleton, "Hips")
	var spine := Grip._bone(skeleton, "Spine")
	if hips < 0:
		return
	var feet := {}
	for side in ["Left", "Right"]:
		var foot := Grip._bone(skeleton, side + "Foot")
		if foot >= 0:
			feet[side] = skeleton.get_bone_global_pose(foot)
	var leg_length := 0.0
	var up_leg := Grip._bone(skeleton, "LeftUpLeg")
	var leg := Grip._bone(skeleton, "LeftLeg")
	var foot_bone := Grip._bone(skeleton, "LeftFoot")
	if up_leg >= 0 and leg >= 0 and foot_bone >= 0:
		leg_length = skeleton.get_bone_rest(leg).origin.length() + skeleton.get_bone_rest(foot_bone).origin.length()
	# Desce o quadril no espaço do esqueleto (Y para cima), convertido para o espaço do pai.
	var drop := Vector3(0, -leg_length * CROUCH_DROP * w, 0)
	var parent := skeleton.get_bone_parent(hips)
	if parent >= 0:
		drop = skeleton.get_bone_global_pose(parent).basis.inverse() * drop
	skeleton.set_bone_pose_position(hips, skeleton.get_bone_pose_position(hips) + drop)
	if spine >= 0:
		var spine_global := skeleton.get_bone_global_pose(spine).basis
		# Frente do modelo é +Z no espaço do esqueleto: girar em X leva o topo para a frente.
		Grip._set_global_rotation(skeleton, spine, Basis(Vector3.RIGHT, CROUCH_LEAN * crouch_weight * (1.0 - _smooth(_crouch_idle_weight))) * spine_global)
	for side in feet:
		_leg_ik(side, (feet[side] as Transform3D).origin, Vector3(0, 0, 1))
		Grip._set_global_rotation(skeleton, Grip._bone(skeleton, side + "Foot"), (feet[side] as Transform3D).basis)

# ------------------------------------------------------------- degraus ---
# Pés no degrau. O corpo segue a rampa invisível que passa pelo meio dos
# degraus; cada pé procura o chão embaixo dele por raio, primeiro nos degraus
# (camada LAYER_FOOT_PROBE, parkour_district._stairs) e depois no mundo. O
# quadril desce o necessário para o pé mais baixo alcançar o degrau dele e o
# outro pé sobe por IK. No ar os pés voltam ao clipe.
const FOOT_PROBE := 0.6 # alcance do raio acima/abaixo da origem do personagem (m)
const FOOT_STEP_LAYER := 8 # hitbox.gd LAYER_FOOT_PROBE
## Pés no chão em degraus e rampas (raio por pé + IK de perna). Desligue para
## comparar ou se pesar.
@export var foot_ik_enabled := true
var _foot_offsets := {"Left": 0.0, "Right": 0.0}
var _airborne := false

const FOOT_SWING_HEIGHT := 0.17 # tornozelo acima disto (m, sobre a origem) = pé no ar

## Altura do chão embaixo de `point` em relação à origem: degraus primeiro, depois o mundo.
func _ground_offset(space: PhysicsDirectSpaceState3D, point: Vector3, base_y: float) -> float:
	var from := Vector3(point.x, base_y + FOOT_PROBE, point.z)
	var to := Vector3(point.x, base_y - FOOT_PROBE, point.z)
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, FOOT_STEP_LAYER))
	if hit.is_empty():
		hit = space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1))
	if hit.is_empty():
		return 0.0
	return clampf((hit["position"] as Vector3).y - base_y, -FOOT_PROBE, FOOT_PROBE)

func set_foot_ik(value: bool) -> void:
	foot_ik_enabled = value
	if not value:
		_foot_offsets = {"Left": 0.0, "Right": 0.0}

func _apply_foot_ik() -> void:
	if not foot_ik_enabled or prone_weight > 0.01 or not is_inside_tree():
		return
	if _airborne:
		_foot_offsets = {"Left": 0.0, "Right": 0.0}
		return
	var hips := Grip._bone(skeleton, "Hips")
	if hips < 0:
		return
	var space := get_world_3d().direct_space_state
	var to_world := skeleton.global_transform
	var to_local := to_world.affine_inverse().basis
	var base_y := global_position.y
	var feet := {}
	var lowest := 0.0
	for side in ["Left", "Right"]:
		var foot := Grip._bone(skeleton, side + "Foot")
		if foot < 0:
			return
		var pose := skeleton.get_bone_global_pose(foot)
		var world := to_world * pose.origin
		var target := _ground_offset(space, world, base_y)
		# Pé no ar (o clipe levantou o tornozelo): olha também embaixo da ponta
		# do pé e sobe rápido, para não atravessar a quina do próximo degrau.
		# Pé apoiado: só o tornozelo, suave.
		var rate := 18.0
		if world.y - base_y > FOOT_SWING_HEIGHT:
			var toe := Grip._bone(skeleton, side + "ToeBase")
			if toe >= 0:
				target = maxf(target, _ground_offset(space, to_world * skeleton.get_bone_global_pose(toe).origin, base_y))
			if target > float(_foot_offsets[side]):
				rate = 45.0
		_foot_offsets[side] = lerpf(float(_foot_offsets[side]), target, minf(1.0, _last_delta * rate))
		feet[side] = [foot, pose]
		lowest = minf(lowest, float(_foot_offsets[side]))
	var drop := to_local * Vector3(0, lowest, 0)
	var parent := skeleton.get_bone_parent(hips)
	if parent >= 0:
		drop = skeleton.get_bone_global_pose(parent).basis.inverse() * drop
	skeleton.set_bone_pose_position(hips, skeleton.get_bone_pose_position(hips) + drop)
	for side in feet:
		var foot: int = feet[side][0]
		var pose: Transform3D = feet[side][1]
		_leg_ik(side, pose.origin + to_local * Vector3(0, float(_foot_offsets[side]), 0), Vector3(0, 0, 1))
		Grip._set_global_rotation(skeleton, foot, pose.basis)

## IK de duas juntas (coxa e canela) até `target`, com o joelho apontando para `pole`.
func _leg_ik(side: String, target: Vector3, pole: Vector3) -> void:
	_two_bone_ik(Grip._bone(skeleton, side + "UpLeg"), Grip._bone(skeleton, side + "Leg"), Grip._bone(skeleton, side + "Foot"), target, pole)

func _two_bone_ik(upper: int, lower: int, foot: int, target: Vector3, pole: Vector3) -> void:
	if upper < 0 or lower < 0 or foot < 0:
		return
	var upper_pose := skeleton.get_bone_global_pose(upper)
	var upper_length := skeleton.get_bone_rest(lower).origin.length()
	var lower_length := skeleton.get_bone_rest(foot).origin.length()
	var offset := target - upper_pose.origin
	var distance := clampf(offset.length(), 0.001, upper_length + lower_length - 0.0001)
	var direction := offset.normalized()
	var bend := pole - direction * pole.dot(direction)
	if bend.length_squared() < 0.00001:
		return
	bend = bend.normalized()
	var along := (upper_length * upper_length - lower_length * lower_length + distance * distance) / (2.0 * distance)
	var outward := sqrt(maxf(0.0, upper_length * upper_length - along * along))
	var knee := upper_pose.origin + direction * along + bend * outward
	var upper_dir := (upper_pose.basis * skeleton.get_bone_rest(lower).origin).normalized()
	Grip._set_global_rotation(skeleton, upper, Basis(Quaternion(upper_dir, (knee - upper_pose.origin).normalized())) * upper_pose.basis)
	var lower_pose := skeleton.get_bone_global_pose(lower)
	var lower_dir := (lower_pose.basis * skeleton.get_bone_rest(foot).origin).normalized()
	var reach := upper_pose.origin + direction * distance
	Grip._set_global_rotation(skeleton, lower, Basis(Quaternion(lower_dir, (reach - lower_pose.origin).normalized())) * lower_pose.basis)

# ---------------------------------------------------- pose parada em pé ---
# Parado e desarmado, todos os personagens ficam na mesma pose: em pé e
# ereto (coluna e cabeça na vertical), pernas quase esticadas com os pés
# embaixo do quadril e braços retos caindo ao lado do corpo. Corrige o clipe
# de respiração (cotovelos dobrados, mãos à frente) e o retarget do Manequim
# (tronco curvado, joelhos dobrados); a respiração do clipe continua por baixo.
# Entra e sai suave ao começar/parar de andar.
const STAND_ARM_REACH := 0.97 # fração do braço esticado (cotovelo quase reto)
const STAND_LEG_REACH := 0.985 # fração da perna esticada (joelho quase reto)
const STAND_ARM_OUT := 0.05 # m para fora do ombro: a mão passa ao lado da coxa
const STAND_ARM_FORWARD := 0.02 # m à frente do ombro
const STAND_FOOT_OUT := 0.03 # m para fora do quadril (base um pouco aberta)
const STAND_BLEND_RATE := 4.0
var stand_weight := 0.0
var stand_pose_enabled := true

func _apply_stand_pose() -> void:
	var calm := stand_pose_enabled and current_clip in ["idle_unarmed", "idle_with_rifle"] and not _airborne and crouch_weight < 0.01 and prone_weight < 0.01 and work_action.is_empty()
	stand_weight = move_toward(stand_weight, 1.0 if calm else 0.0, _last_delta * STAND_BLEND_RATE)
	var w := _smooth(stand_weight)
	if w <= 0.001:
		return
	# Armado ou não: em pé e ereto. Os braços só caem ao lado do corpo sem
	# arma; com arma as mãos seguem o cabo (_update_weapon_mount, depois).
	_stand_legs(w)
	_stand_upright(w)
	if unarmed_weight > 0.001:
		_stand_arms(w * unarmed_weight)

## Pés embaixo do quadril e o quadril sobe até as pernas ficarem quase retas.
func _stand_legs(w: float) -> void:
	var hips := Grip._bone(skeleton, "Hips")
	var hips_origin := skeleton.get_bone_global_pose(hips).origin
	var plans := []
	var lift := INF
	for side in ["Left", "Right"]:
		var up_leg := Grip._bone(skeleton, side + "UpLeg")
		var leg := Grip._bone(skeleton, side + "Leg")
		var foot := Grip._bone(skeleton, side + "Foot")
		var hip := skeleton.get_bone_global_pose(up_leg).origin
		var foot_pose := skeleton.get_bone_global_pose(foot)
		var outward := hip - hips_origin
		outward.y = 0.0
		outward = outward.normalized() if outward.length_squared() > 0.000001 else Vector3.ZERO
		var under := Vector3(hip.x, foot_pose.origin.y, hip.z) + outward * STAND_FOOT_OUT
		var target := foot_pose.origin.lerp(under, w)
		var length := (skeleton.get_bone_rest(leg).origin.length() + skeleton.get_bone_rest(foot).origin.length()) * STAND_LEG_REACH
		var across := Vector2(target.x - hip.x, target.z - hip.z).length()
		var height := sqrt(maxf(length * length - across * across, 0.0))
		lift = minf(lift, target.y + height - hip.y)
		plans.append([side, target, foot_pose.basis])
	if lift != INF:
		var raise := Vector3(0, lift * w, 0)
		var parent := skeleton.get_bone_parent(hips)
		if parent >= 0:
			raise = skeleton.get_bone_global_pose(parent).basis.inverse() * raise
		skeleton.set_bone_pose_position(hips, skeleton.get_bone_pose_position(hips) + raise)
	for plan in plans:
		_leg_ik(plan[0], plan[1], Vector3(0, 0, 1))
		Grip._set_global_rotation(skeleton, Grip._bone(skeleton, plan[0] + "Foot"), plan[2])

## Tronco, pescoço e cabeça na vertical (tira a curvatura para a frente/lado).
func _stand_upright(w: float) -> void:
	# Só a coluna endireita; a cabeça mantém a orientação do clipe (olhando para
	# a frente). Endireitar o pescoço jogaria a cabeça para trás (o pescoço
	# humano é naturalmente inclinado para a frente).
	var head := Grip._bone(skeleton, "Head")
	var head_basis := skeleton.get_bone_global_pose(head).basis if head >= 0 else Basis.IDENTITY
	for link in [["Spine", "Neck", 1.0]]:
		var bone := Grip._bone(skeleton, link[0])
		var tip := Grip._bone(skeleton, link[1])
		if bone < 0 or tip < 0:
			continue
		var pose := skeleton.get_bone_global_pose(bone)
		var along := skeleton.get_bone_global_pose(tip).origin - pose.origin
		if along.length_squared() < 0.000001:
			continue
		along = along.normalized()
		var wanted := along.lerp(Vector3.UP, w * float(link[2])).normalized()
		if along.dot(wanted) > 0.99999:
			continue
		Grip._set_global_rotation(skeleton, bone, Basis(Quaternion(along, wanted)) * pose.basis)
	if head >= 0:
		Grip._set_global_rotation(skeleton, head, head_basis)

## Braços retos, caindo do ombro ao lado do corpo; cotovelo para trás e punho reto.
func _stand_arms(w: float) -> void:
	var chest := Grip._bone(skeleton, "Spine2")
	var torso := skeleton.get_bone_global_pose(chest).origin
	for side in ["Left", "Right"]:
		var upper := Grip._bone(skeleton, side + "Arm")
		var fore := Grip._bone(skeleton, side + "ForeArm")
		var hand := Grip._bone(skeleton, side + "Hand")
		var shoulder := skeleton.get_bone_global_pose(upper).origin
		var lateral := shoulder - torso
		lateral.y = 0.0
		if lateral.length_squared() < 0.0001:
			continue
		lateral = lateral.normalized()
		var length := skeleton.get_bone_rest(fore).origin.length() + skeleton.get_bone_rest(hand).origin.length()
		var target := shoulder + Vector3.DOWN * length * STAND_ARM_REACH + lateral * STAND_ARM_OUT + Vector3(0, 0, STAND_ARM_FORWARD)
		var current := skeleton.get_bone_global_pose(hand).origin
		_two_bone_ik(upper, fore, hand, current.lerp(target, w), lateral * 0.3 + Vector3(0, 0, -1))
		var rest := skeleton.get_bone_rest(hand).basis.get_rotation_quaternion()
		skeleton.set_bone_pose_rotation(hand, skeleton.get_bone_pose_rotation(hand).slerp(rest, w))

# ------------------------------------------------------ braços desarmado ---
## Sem arma: mãos ao lado do quadril, balançando ao andar (os clipes seguram um fuzil).
var _run_arms := 0.0

func _relax_arms(weight: float) -> void:
	var hips := Grip._bone(skeleton, "Hips")
	var chest := Grip._bone(skeleton, "Spine2")
	if hips < 0 or chest < 0:
		return
	var torso := skeleton.get_bone_global_pose(chest).origin
	var hip := skeleton.get_bone_global_pose(hips).origin
	var length := maxf(animation_player.current_animation_length, 0.01)
	var phase := animation_player.current_animation_position / length * TAU
	for side in ["Left", "Right"]:
		var upper := Grip._bone(skeleton, side + "Arm")
		var hand := Grip._bone(skeleton, side + "Hand")
		if upper < 0 or hand < 0:
			continue
		var shoulder := skeleton.get_bone_global_pose(upper).origin
		var lateral := shoulder - torso
		lateral.y = 0.0
		if lateral.length_squared() < 0.0001:
			continue
		lateral = lateral.normalized()
		var swing := sin(phase + (0.0 if side == "Left" else PI)) * 0.2 * _move_amount
		# Mão à frente sobe um pouco (cotovelo dobra), atrás fica mais baixa.
		var relaxed := Vector3(hip.x, hip.y + 0.03 + maxf(swing, 0.0) * 0.35, hip.z) + lateral * 0.24 + Vector3(0, 0, 0.03 + swing)
		var current := skeleton.get_bone_global_pose(hand).origin
		var target := current.lerp(relaxed, weight)
		# Cotovelo para trás e um pouco para fora; punho reto (pose de descanso da mão).
		_two_bone_ik(upper, Grip._bone(skeleton, side + "ForeArm"), hand, target, lateral * 0.4 + Vector3(0, 0, -1))
		skeleton.set_bone_pose_rotation(hand, skeleton.get_bone_rest(hand).basis.get_rotation_quaternion())

func play_action(action: String) -> bool:
	if not ready_ok:
		return false
	if action in ["punch", "elbow_punch"]:
		stop_overlay()
		current_clip = action
		animation_player.play(action, 0.12)
		animation_player.speed_scale = 1.0
		return true
	if ACTIONS.has(action):
		var spec: Array = ACTIONS[action]
		return play_overlay(spec[0], spec[1], float(spec[2]), float(spec[3]), float(spec[4]))
	if action.begins_with("ual:"):
		return play_overlay(action.substr(4), "full")
	return false

## Same as play_action, but held for `seconds` (repeating short clips).
func play_action_for(action: String, seconds: float) -> bool:
	if not ready_ok or not ACTIONS.has(action):
		return false
	var spec: Array = ACTIONS[action]
	return play_overlay(spec[0], spec[1], float(spec[2]), float(spec[3]), seconds)

# ------------------------------------------------- camada de ações (UAL2) ---
# Clipes da Universal Animation Library 2 (Quaternius, CC0), retargetizados para
# o rig do Ch31 por tools/characters/build_ual2_clips.gd. Tocam POR CIMA da
# locomoção: cada osso da máscara é amostrado do clipe e misturado com o peso
# da ação (entra e sai suave), então as pernas continuam andando numa ação de
# tronco e o IK/mira por baixo não "estala" quando a ação acaba.
const UAL_DIR := "res://assets/personagens/ual2/clips/"
const UAL_CLIPS := ["chest_open", "climbup_1m", "consume", "farm_harvest", "farm_plantseed", "farm_watering", "hit_knockback", "idle_foldarms", "idle_lantern", "idle_no", "idle_rail", "idle_rail_call", "idle_shield", "idle_shield_break", "idle_talkingphone", "laytoidle", "melee_hook", "melee_hook_rec", "ninjajump_idle", "ninjajump_land", "ninjajump_start", "overhandthrow", "shield_dash", "shield_oneshot", "slide", "slide_exit", "slide_start", "sword_block", "sword_dash", "sword_heavy_combo", "sword_regular_a", "sword_regular_a_rec", "sword_regular_b", "sword_regular_b_rec", "sword_regular_c", "sword_regular_combo", "treechopping", "walk_carry", "yes", "zombie_idle", "zombie_scratch", "zombie_walk_fwd"]
## Universal Animation Library 1 (mesmo rig, mesmo build_ual2_clips.gd com
## "-- ual1"): reações, morte, pistola, agachar, rolar, sentar, nadar...
## Os nomes não colidem com os da UAL2; todos ficam no mesmo ual_clips.
const UAL1_DIR := "res://assets/personagens/ual1/clips/"
const UAL1_CLIPS := ["crouch_fwd", "crouch_idle", "dance", "death01", "driving", "fixing_kneeling", "hit_chest", "hit_head", "idle", "idle_talking", "idle_torch", "interact", "jog_fwd", "jump", "jump_land", "jump_start", "pickup_table", "pistol_aim_down", "pistol_aim_neutral", "pistol_aim_up", "pistol_idle", "pistol_reload", "pistol_shoot", "punch_cross", "punch_jab", "push", "roll", "sitting_enter", "sitting_exit", "sitting_idle", "sitting_talking", "spell_simple_enter", "spell_simple_exit", "spell_simple_idle", "spell_simple_shoot", "sprint", "swim_fwd", "swim_idle", "sword_attack", "sword_idle", "walk", "walk_formal"]
const DEATH_CLIP := "death01"
## Gatilhos do jogo -> [clipe, máscara, velocidade, peso máximo, segundos (-1 = clipe todo)].
const ACTIONS := {
	"throw": ["overhandthrow", "upper", 1.25, 1.0, -1.0], # granada
	"consume": ["consume", "arms", 1.0, 1.0, -1.0], # comer, beber, remédio
	"open": ["chest_open", "full", 1.2, 1.0, -1.0], # revistar recipiente / caixa
	"harvest": ["farm_harvest", "full", 1.3, 1.0, -1.0], # colher fruta do arbusto
	"plant": ["farm_plantseed", "full", 1.0, 1.0, -1.0],
	"hit": ["hit_chest", "upper", 1.0, 0.8, -1.0], # tranco de um tiro forte (UAL1, 0,33 s)
	"get_up": ["laytoidle", "full", 1.3, 1.0, -1.0], # levantar do chão
	"climb": ["climbup_1m", "full", 1.0, 1.0, -1.0],
	"hook": ["melee_hook", "upper", 1.0, 1.0, -1.0],
	"yes": ["yes", "upper", 1.0, 1.0, 2.5],
	"no": ["idle_no", "upper", 1.0, 1.0, 2.5],
	"wave": ["idle_rail_call", "upper", 1.0, 1.0, 2.5],
	"scratch": ["zombie_scratch", "upper", 1.0, 1.0, -1.0],
}
## Parado e desarmado por um tempo: uma destas, uma vez (cancela ao mexer).
const IDLE_FIDGETS := ["idle_foldarms", "idle_talkingphone", "idle_rail", "idle_no"]
const IDLE_FIDGET_DELAY := 9.0
const OVERLAY_FADE_IN := 0.16
const OVERLAY_FADE_OUT := 0.22
static var _ual_cache := {} # modelo -> {clip: [Animation, [[track, bone, type], ...]]}
var ual_clips := {}
var _overlay_name := ""
var _overlay_mask := ""
var _overlay_time := 0.0
var _overlay_speed := 1.0
var _overlay_max := 1.0
var _overlay_weight := 0.0
var _overlay_until := -1.0 # seconds of a looping clip to play (-1 = one cycle)
var _overlay_stopping := false
var _overlay_fidget := false
var overlay_hold_hips := false # a ação não mexe na altura do quadril (escalada)
var _overlay_hold_end := false # para no último quadro em vez de sair (morte)
var _idle_time := 0.0
var _fidget_index := 0
var _masks := {}

func has_action(action: String) -> bool:
	return ACTIONS.has(action) and ual_clips.has(ACTIONS[action][0])

func is_overlay_playing() -> bool:
	return not _overlay_name.is_empty()

func play_overlay(clip_name: String, mask: String = "full", speed: float = 1.0, max_weight: float = 1.0, seconds: float = -1.0) -> bool:
	if not ready_ok or not ual_clips.has(clip_name):
		return false
	if current_clip in ["punch", "elbow_punch"]:
		current_clip = ""
	# Restarting the same one-shot (two hits in a row) keeps the weight: no pop.
	if clip_name != _overlay_name:
		_overlay_weight = 0.0 if _overlay_name.is_empty() else _overlay_weight * 0.5
	_overlay_name = clip_name
	_overlay_mask = mask
	_overlay_time = 0.0
	_overlay_speed = speed
	_overlay_max = max_weight
	_overlay_until = seconds
	_overlay_stopping = false
	_overlay_fidget = false
	overlay_hold_hips = false
	_overlay_hold_end = false
	return true

## Morte: o corpo cai com o Death01 (UAL1) e fica deitado no último quadro
## até clear_death() (renascer). Precisa de animate() seguindo a cada quadro.
func play_death() -> bool:
	if not play_overlay(DEATH_CLIP, "full"):
		return false
	_overlay_hold_end = true
	return true

## Volta na hora para a pose normal (renascer não pode mostrar o corpo caído).
func clear_death() -> void:
	if _overlay_name == DEATH_CLIP:
		_overlay_name = ""
		_overlay_weight = 0.0
	_overlay_hold_end = false

## Escalada: o clipe inteiro em `seconds`, sem a subida do quadril (quem sobe
## é a cápsula do jogador; o clipe só mexe braços, pernas e tronco).
func play_climb(clip_name: String, seconds: float) -> bool:
	if not ual_clips.has(clip_name):
		return false
	var clip: Animation = ual_clips[clip_name][0]
	if not play_overlay(clip_name, "full", clip.length / maxf(seconds, 0.05)):
		return false
	overlay_hold_hips = true
	return true

## Fade the current action out (it keeps playing while it fades).
func stop_overlay() -> void:
	if not _overlay_name.is_empty():
		_overlay_stopping = true
		_overlay_hold_end = false

func _load_ual_clips(skeleton_path: String, hip_scale: float, retarget: bool, hip_anchor: Vector3) -> void:
	var key := "%s|%s|%.3f|%s" % [model_path, skeleton_path, hip_scale, _rest_fixes.keys()]
	if not _ual_cache.has(key):
		var built := {}
		var paths := {}
		for clip_name in UAL_CLIPS:
			paths[clip_name] = UAL_DIR + clip_name + ".tres"
		for clip_name in UAL1_CLIPS:
			paths[clip_name] = UAL1_DIR + clip_name + ".tres"
		for clip_name in HM_AIR_CLIPS:
			paths[clip_name] = UNARMED_DIR + clip_name + ".tres"
		for clip_name in paths:
			var source := load(paths[clip_name]) as Animation
			if source == null:
				continue
			var clip := source.duplicate() as Animation
			if retarget:
				_retarget_clip(clip, skeleton_path, hip_scale)
			_make_in_place(clip, hip_anchor)
			var tracks := []
			for t in clip.get_track_count():
				var bone := skeleton.find_bone(String(clip.track_get_path(t)).get_slice(":", 1))
				var type := clip.track_get_type(t)
				if bone >= 0 and (type == Animation.TYPE_ROTATION_3D or type == Animation.TYPE_POSITION_3D):
					tracks.append([t, bone, type])
			built[clip_name] = [clip, tracks]
		_ual_cache[key] = built
	ual_clips = _ual_cache[key]

## Per-bone weight of a mask: "full" everything; "upper" from the spine up
## (lower spine blends so the hips keep walking); "arms" shoulders down to the
## fingers with a little chest and head.
func _mask_weights(mask: String) -> PackedFloat32Array:
	if _masks.has(mask):
		return _masks[mask]
	var weights := PackedFloat32Array()
	weights.resize(skeleton.get_bone_count())
	for bone in skeleton.get_bone_count():
		var suffix := String(skeleton.get_bone_name(bone)).trim_prefix(bone_prefix)
		var limb := suffix.contains("Shoulder") or suffix.contains("Arm") or suffix.contains("Hand")
		var w := 0.0
		match mask:
			"full":
				w = 1.0
			"stance":
				# Postura de tiro: tronco de cima, pescoço, cabeça e braços da pose; quadril e Spine do passo.
				if limb or suffix in ["Spine1", "Spine2", "Neck", "Head", "HeadTop_End"]:
					w = 1.0
			"upper":
				if limb or suffix in ["Spine2", "Neck", "Head", "HeadTop_End"]:
					w = 1.0
				elif suffix == "Spine1":
					w = 0.7
				elif suffix == "Spine":
					w = 0.4
			"air_body":
				# Pulo HumanM: pernas, quadril, tronco e cabeça do clipe; os braços
				# dele abrem em Y/cruz (vistos de frente), então só um pouco deles.
				w = AIR_ARMS_WEIGHT if limb else 1.0
			"air_body_run":
				# Pulo correndo: o tronco fica em parte com a inclinação do passo.
				if limb:
					w = AIR_ARMS_WEIGHT
				elif suffix.begins_with("Spine") or suffix in ["Neck", "Head"]:
					w = AIR_RUN_TORSO_WEIGHT
				else:
					w = 1.0
			"legs":
				# Quadril e pernas; a coluna só um pouco (os braços seguem a arma/mira).
				if suffix == "Hips" or suffix.contains("Leg") or suffix.contains("Foot") or suffix.contains("Toe"):
					w = 1.0
				elif suffix == "Spine":
					w = 0.5
				elif suffix == "Spine1":
					w = 0.25
			"arms":
				if limb:
					w = 1.0
				elif suffix in ["Neck", "Head"]:
					w = 0.5
				elif suffix == "Spine2":
					w = 0.35
		weights[bone] = w
	_masks[mask] = weights
	return weights

func _smooth(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

## Advances the action clock and its blend weight; ends finished actions.
func _advance_overlay() -> void:
	if _overlay_name.is_empty():
		return
	var clip: Animation = ual_clips[_overlay_name][0]
	_overlay_time += _last_delta * _overlay_speed
	if _overlay_hold_end:
		_overlay_time = minf(_overlay_time, clip.length)
		_overlay_weight = move_toward(_overlay_weight, _overlay_max, _last_delta / OVERLAY_FADE_IN)
		return
	# One cycle, or only `_overlay_until` seconds of it (a loop, or the first
	# part of a one-shot, e.g. the recoil of a knockback without the fall).
	var looping := clip.loop_mode != Animation.LOOP_NONE
	var span := _overlay_until if _overlay_until >= 0.0 else (INF if looping else clip.length)
	var remaining := (span - _overlay_time) / maxf(_overlay_speed, 0.01)
	if remaining <= OVERLAY_FADE_OUT:
		_overlay_stopping = true
	var target := 0.0 if _overlay_stopping else _overlay_max
	var rate := (1.0 / OVERLAY_FADE_OUT) if _overlay_stopping else (1.0 / OVERLAY_FADE_IN)
	_overlay_weight = move_toward(_overlay_weight, target, _last_delta * rate * maxf(_overlay_max, 0.01))
	if _overlay_stopping and _overlay_weight <= 0.001:
		_overlay_name = ""
		_overlay_weight = 0.0
		_overlay_fidget = false

## Weight the arms currently get from the action (0 when none touches them).
func _overlay_arm_weight() -> float:
	if _overlay_name.is_empty():
		return 0.0
	return _smooth(_overlay_weight / maxf(_overlay_max, 0.01)) * _overlay_max

func _apply_overlay() -> void:
	if _overlay_name.is_empty() or _overlay_weight <= 0.001:
		return
	var entry: Array = ual_clips[_overlay_name]
	var clip: Animation = entry[0]
	# A one-shot asked to last longer than itself repeats (eating for 3 s).
	var repeat := clip.loop_mode != Animation.LOOP_NONE or _overlay_until > clip.length
	var t := fmod(_overlay_time, clip.length) if repeat else minf(_overlay_time, clip.length)
	var weight := _smooth(_overlay_weight / maxf(_overlay_max, 0.01)) * _overlay_max
	_blend_ual(_overlay_name, t, weight, _overlay_mask, not overlay_hold_hips)

## Mixes one UAL clip at time `t` over the current pose (per-bone mask weight × `weight`).
func _blend_ual(clip_name: String, t: float, weight: float, mask_name: String, with_hips := true) -> void:
	var entry: Array = ual_clips.get(clip_name, [])
	if entry.is_empty() or weight <= 0.001:
		return
	_blend_anim(entry[0], entry[1], t, weight, mask_name, with_hips)

## Same for any clip already retargeted to this rig; `tracks` = [[track, bone, type], ...].
func _blend_anim(clip: Animation, tracks: Array, t: float, weight: float, mask_name: String, with_hips := true) -> void:
	var mask := _mask_weights(mask_name)
	for track_info in tracks:
		var bone: int = track_info[1]
		var w := mask[bone] * weight
		if w <= 0.001:
			continue
		if track_info[2] == Animation.TYPE_ROTATION_3D:
			var q := clip.rotation_track_interpolate(track_info[0], t)
			skeleton.set_bone_pose_rotation(bone, skeleton.get_bone_pose_rotation(bone).slerp(q, w))
		elif with_hips:
			var p := clip.position_track_interpolate(track_info[0], t)
			skeleton.set_bone_pose_position(bone, skeleton.get_bone_pose_position(bone).lerp(p, w))

# ------------------------------------------ pernas direcionais (armado) ---
# Armado só existem o andar e a corrida para a frente (walk_with_rifle,
# run_in_place): de lado ou de ré os pés andavam para a frente e o corpo
# deslizava. As pernas passam a vir do ciclo desarmado da direção do
# movimento (8 direções, andar/trote, na velocidade do chão do clipe) e o
# tronco e os braços seguem com a arma; o peito volta a olhar para onde
# olhava antes (o quadril do clipe de lado gira o corpo junto).
const ARMED_LEGS_RATE := 6.0 # 1/s para entrar/sair
const ARMED_LEGS_MAX_LEAN := 0.22 # rad: inclinação máxima do tronco andando armado
var _armed_legs_weight := 0.0
var _armed_legs_clip := ""
var _armed_legs_phase := 0.0 # 0..1 do passo; trocar de direção mantém a fase
var _armed_legs_speed := 1.0
## Giro do quadril para a direção do movimento (rad, em volta da vertical).
const ARMED_LEGS_HIP_MAX := 80.0 # graus
const ARMED_LEGS_HIP_RATE := 10.0 # 1/s
var _armed_legs_hip_target := 0.0
var _armed_legs_hip_yaw := 0.0
var _clip_tracks := {} # clipe da biblioteca -> [[track, bone, type], ...]

func _tracks_of(clip_name: String) -> Array:
	if not _clip_tracks.has(clip_name):
		var tracks := []
		var clip := animation_player.get_animation(clip_name)
		for t in clip.get_track_count():
			var bone := skeleton.find_bone(String(clip.track_get_path(t)).get_slice(":", 1))
			var type := clip.track_get_type(t)
			if bone >= 0 and (type == Animation.TYPE_ROTATION_3D or type == Animation.TYPE_POSITION_3D):
				tracks.append([t, bone, type])
		_clip_tracks[clip_name] = tracks
	return _clip_tracks[clip_name]

func _update_armed_legs(moving: bool, running: bool, planar_velocity: Vector3) -> void:
	var want := _body_armed() and moving and not (running and crouch_weight < 0.5) and swim_weight < 0.01 and prone_weight < 0.5 and work_action.is_empty() and not bow_active
	if want:
		var angle := rad_to_deg(atan2(planar_velocity.x, -planar_velocity.z))
		_direction_sector = _pick_sector(angle)
		# Para a frente o andar com fuzil já pisa certo (e sobe escada melhor que
		# o trote, que voa entre os passos): pernas direcionais só fora dele.
		if _direction_sector == 0:
			want = false
	if want:
		var speed := Vector2(planar_velocity.x, planar_velocity.z).length()
		var gait := "jog_unarmed" if speed > UNARMED_JOG_SPEED and crouch_weight < 0.5 else "walk_unarmed"
		# Os clipes de lado/diagonal abrem as pernas num passo lateral enorme
		# (espacate a 5 m/s). As pernas usam o ciclo para a frente ou para trás e
		# o quadril gira para a direção do movimento (_armed_legs_hip_target);
		# o tronco volta para a mira em _apply_armed_legs.
		var angle := rad_to_deg(atan2(planar_velocity.x, -planar_velocity.z))
		var backward := _direction_sector in [3, 4, 5]
		var hip_angle := angle - (signf(angle) * 180.0 if backward else 0.0)
		_armed_legs_hip_target = deg_to_rad(clampf(hip_angle, -ARMED_LEGS_HIP_MAX, ARMED_LEGS_HIP_MAX))
		var clip: String = gait + ("_backward" if backward else "")
		if not animation_player.has_animation(clip):
			clip = gait
		if animation_player.has_animation(clip):
			_armed_legs_clip = clip
			var ground := float(animation_player.get_animation(clip).get_meta("ground_speed", 1.5))
			_armed_legs_speed = clampf(speed / maxf(ground, 0.1), UNARMED_RATE_MIN, UNARMED_RATE_MAX)
		else:
			want = false
	_armed_legs_weight = move_toward(_armed_legs_weight, 1.0 if want else 0.0, _last_delta * ARMED_LEGS_RATE)
	if not want:
		_armed_legs_hip_target = 0.0
	_armed_legs_hip_yaw = lerp_angle(_armed_legs_hip_yaw, _armed_legs_hip_target, minf(1.0, _last_delta * ARMED_LEGS_HIP_RATE))
	if not _armed_legs_clip.is_empty():
		var length := animation_player.get_animation(_armed_legs_clip).length
		_armed_legs_phase = fposmod(_armed_legs_phase + _last_delta * _armed_legs_speed / maxf(length, 0.01), 1.0)

func _apply_armed_legs() -> void:
	if _armed_legs_weight <= 0.001 or _armed_legs_clip.is_empty():
		return
	var clip := animation_player.get_animation(_armed_legs_clip)
	var left := Grip._bone(skeleton, "LeftArm")
	var right := Grip._bone(skeleton, "RightArm")
	var spine := Grip._bone(skeleton, "Spine")
	var before := Vector3.ZERO
	if left >= 0 and right >= 0:
		before = skeleton.get_bone_global_pose(right).origin - skeleton.get_bone_global_pose(left).origin
	var w := _smooth(_armed_legs_weight)
	_blend_anim(clip, _tracks_of(_armed_legs_clip), _armed_legs_phase * clip.length, w, "legs")
	# Quadril (raiz) virado para onde ele anda.
	var hips := Grip._bone(skeleton, "Hips")
	if hips >= 0 and absf(_armed_legs_hip_yaw) > 0.001:
		var turn := Quaternion(Vector3.UP, -_armed_legs_hip_yaw * w)
		skeleton.set_bone_pose_rotation(hips, (turn * skeleton.get_bone_pose_rotation(hips)).normalized())
	if spine < 0 or before.length_squared() < 0.000001:
		return
	# Peito de volta para a mesma direção (só o giro em volta da vertical),
	# repartido pela coluna para a torção não quebrar num osso só.
	var after := skeleton.get_bone_global_pose(right).origin - skeleton.get_bone_global_pose(left).origin
	var a := Vector2(before.x, before.z)
	var b := Vector2(after.x, after.z)
	if a.length_squared() < 0.000001 or b.length_squared() < 0.000001:
		return
	var yaw := b.angle_to(a)
	var column: Array[int] = []
	for bone_name in ["Spine", "Spine1", "Spine2"]:
		var bone := Grip._bone(skeleton, bone_name)
		if bone >= 0:
			column.append(bone)
	for bone in column:
		Grip._set_global_rotation(skeleton, bone, Basis(Vector3.UP, -yaw / column.size()) * skeleton.get_bone_global_pose(bone).basis)
	# O trote de ré joga o tronco para trás (a arma subia): tronco quase em pé.
	_limit_torso_lean(ARMED_LEGS_MAX_LEAN, w)

# ------------------------------------------------ pulo, queda e aterrissagem ---
# Camada UAL1 por cima da locomoção: no ar, a impulsão do Jump_Start (depois do
# agachamento, que o pulo do jogo não tem) e o ciclo Jump; ao tocar o chão, o
# amortecimento do Jump_Land, mais fundo quanto maior a queda e mais leve
# correndo. Desarmado vale o corpo todo; armado (ou mirando) só as pernas.
const JUMP_START_FROM := 0.11 # s: fim do agachamento do Jump_Start
const JUMP_START_UNTIL := 0.55 # s: depois disso, o ciclo Jump
const AIR_FADE_IN := 0.1
const AIR_GRACE := 0.15 # s no ar sem ter pulado antes de virar pose de queda
const AIR_FADE_OUT := 0.1
## Peso máximo das pernas do clipe de pulo (o resto fica da locomoção).
const AIR_LEGS_MAX := 0.45
const LAND_FROM := 0.04 # s: o Jump_Land começa um pouco acima do chão
const LAND_END := 0.74 # s: quadril de volta à altura normal
const LAND_RATE := 1.35 # amortece mais rápido que o clipe (jogo é ágil)
var _air_time := 0.0
var _air_weight := 0.0
var _air_fall := 0.0 # maior velocidade de queda deste pulo (m/s)
var _air_jumped := false # saiu do chão pulando (e não caindo de uma beirada)
var _land_time := -1.0
var _land_strength := 0.0
## Segundos desde o toque no chão: o pouso entra em LAND_FADE_IN, não no
## quadro do toque (o quadril/pé pulava ~0,25 m num quadro).
var _land_age := 0.0
const LAND_FADE_IN := 0.08
## Sem arma, o pulo usa os clipes HumanM (addon real-controller,
## tools/characters/build_unarmed_locomotion.gd): impulsão, queda em loop e
## pouso com pernas, quadril e tronco do clipe; os braços do clipe abrem em Y
## de frente, então entram só a AIR_ARMS_WEIGHT (máscara "air_body").
const HM_AIR_CLIPS := ["jump_unarmed_start", "fall_unarmed", "land_unarmed"]
const HM_START_FROM := 0.22 # s: depois do agachamento do jump_begin (o pulo do jogo é imediato)
const HM_START_UNTIL := 0.62 # s: dali em diante, a queda em loop
const HM_LAND_FROM := 0.03
const HM_LAND_RATE := 1.3
## Peso dos braços do clipe no pulo sem arma (o resto do braço vem da locomoção).
const AIR_ARMS_WEIGHT := 0.15
## Pulando correndo (acima de AIR_RUN_SPEED m/s), peso do tronco do clipe.
const AIR_RUN_TORSO_WEIGHT := 0.4
const AIR_RUN_SPEED := 3.0
## Ritmo do passo por baixo do pulo enquanto no ar.
const AIR_STRIDE_RATE := 0.15
var _land_full := false # este pouso usa os clipes HumanM de corpo inteiro

func _air_full_body() -> bool:
	return not armed and not aim_active and not bow_active and not _shield_in_hand() and ual_clips.has("fall_unarmed")

func _update_air_state(airborne: bool, vertical_speed: float) -> void:
	if airborne and not _airborne:
		_air_time = 0.0
		_air_fall = 0.0
		_air_jumped = vertical_speed > 1.0
		_land_time = -1.0
	elif not airborne and _airborne:
		# Pela velocidade da queda; jogadores remotos não mandam a vertical: pelo tempo no ar.
		var by_speed := clampf((_air_fall - 2.5) / 8.0, 0.0, 1.0)
		var by_time := clampf((_air_time - 0.25) / 0.9, 0.0, 1.0)
		_land_strength = maxf(by_speed, by_time)
		_land_full = _air_full_body()
		var land_from := HM_LAND_FROM if _land_full else LAND_FROM
		_land_time = land_from if _land_strength > 0.05 else -1.0
		_land_age = 0.0
	if airborne:
		_air_time += _last_delta
		_air_fall = maxf(_air_fall, -vertical_speed)

func _apply_air() -> void:
	if swim_weight > 0.01 or prone_weight > 0.01 or overlay_hold_hips or not work_action.is_empty():
		_air_weight = 0.0
		_land_time = -1.0
		return
	# Só quadril e pernas: no corpo todo o Jump da UAL1 abria os braços em cruz
	# (pose de T) e afastava os joelhos ("sapo"). Os braços seguem a locomoção /
	# a arma, e as pernas do clipe entram a AIR_LEGS_MAX (junta mais os joelhos).
	var mask := "legs"
	# Degrau, rampa e quina tiram o pé do chão por um ou dois quadros: só é
	# "no ar" quem pulou ou já está caindo há AIR_GRACE.
	var in_air := _airborne and (_air_jumped or _air_time > AIR_GRACE)
	_air_weight = move_toward(_air_weight, 1.0 if in_air else 0.0, _last_delta / (AIR_FADE_IN if in_air else AIR_FADE_OUT))
	if _air_full_body():
		_apply_air_full()
		return
	if _air_weight > 0.001:
		var start_t := JUMP_START_FROM + _air_time
		if _air_jumped and start_t < JUMP_START_UNTIL and ual_clips.has("jump_start"):
			_blend_ual("jump_start", start_t, _smooth(_air_weight) * AIR_LEGS_MAX, mask)
		elif ual_clips.has("jump"):
			var loop: Animation = ual_clips["jump"][0]
			_blend_ual("jump", fmod(_air_time, loop.length), _smooth(_air_weight) * AIR_LEGS_MAX, mask)
	if _land_time >= 0.0 and not _land_full:
		_land_time += _last_delta * LAND_RATE
		if _land_time >= LAND_END:
			_land_time = -1.0
		else:
			var p := (_land_time - LAND_FROM) / (LAND_END - LAND_FROM)
			var fade := 1.0 - _smooth((p - 0.55) / 0.45)
			_land_age += _last_delta
			var w := lerpf(0.35, 1.0, _land_strength) * fade * (1.0 - 0.6 * clampf(_move_amount, 0.0, 1.0)) * _smooth(_land_age / LAND_FADE_IN)
			_blend_ual("jump_land", _land_time, w, mask)

## Pulo sem arma (máscara "air_body"). Impulsão (sem o agachamento) e a queda em loop
## no ar; ao tocar o chão, o pouso, mais fundo quanto maior a queda e mais leve
## andando (a locomoção volta por baixo).
func _apply_air_full() -> void:
	var mask := "air_body_run" if _planar_speed > AIR_RUN_SPEED else "air_body"
	var w := _smooth(_air_weight)
	if w > 0.001:
		var start_t := HM_START_FROM + _air_time
		var fall: Animation = ual_clips["fall_unarmed"][0]
		if _air_jumped and start_t < HM_START_UNTIL and ual_clips.has("jump_unarmed_start"):
			_blend_ual("jump_unarmed_start", start_t, w, mask)
		else:
			# Pulando, a queda entra suave sobre o fim da impulsão.
			var into := clampf((start_t - HM_START_UNTIL) / 0.15, 0.0, 1.0) if _air_jumped else 1.0
			if into < 1.0:
				_blend_ual("jump_unarmed_start", HM_START_UNTIL, w, mask)
			_blend_ual("fall_unarmed", fmod(_air_time, fall.length), w * _smooth(into), mask)
	if _land_time >= 0.0 and _land_full:
		if not ual_clips.has("land_unarmed"):
			_land_time = -1.0
			return
		var land: Animation = ual_clips["land_unarmed"][0]
		_land_time += _last_delta * HM_LAND_RATE
		if _land_time >= land.length:
			_land_time = -1.0
		else:
			var p := (_land_time - HM_LAND_FROM) / (land.length - HM_LAND_FROM)
			var fade := 1.0 - _smooth((p - 0.55) / 0.45)
			_land_age += _last_delta
			var lw := lerpf(0.35, 1.0, _land_strength) * fade * (1.0 - 0.6 * clampf(_move_amount, 0.0, 1.0)) * _smooth(_land_age / LAND_FADE_IN)
			_blend_ual("land_unarmed", _land_time, lw, mask)

## Idle fidgets: standing still, unarmed and free for a while plays one idle
## variation (arms folded, phone call, leaning, head shake), cancelled by any input.
func _update_idle_fidget(moving: bool) -> void:
	var calm := not moving and not armed and not _airborne and crouch_weight < 0.01 and prone_weight < 0.01 and work_action.is_empty() and not aim_active and current_clip == "idle_unarmed"
	if not calm:
		_idle_time = 0.0
		if _overlay_fidget:
			stop_overlay()
		return
	if not _overlay_name.is_empty():
		return
	_idle_time += _last_delta
	if _idle_time < IDLE_FIDGET_DELAY:
		return
	_idle_time = 0.0
	var clip_name: String = IDLE_FIDGETS[_fidget_index % IDLE_FIDGETS.size()]
	_fidget_index += 1
	if play_overlay(clip_name, "full", 1.0, 1.0, 5.0):
		_overlay_fidget = true

func _play_clip(clip: String, rate: float) -> void:
	if current_clip != clip:
		current_clip = clip
		animation_player.play(clip, 0.18)
	# Ritmo amortecido: a velocidade real oscila (rampas, colisões) e o passo dava trancos.
	animation_player.speed_scale = lerpf(animation_player.speed_scale, rate, minf(1.0, _last_delta * CLIP_RATE_DAMP))

func _update_weapon_mount() -> void:
	if skeleton == null or weapon_mount == null:
		return
	var chest_bone := Grip._bone(skeleton, "Spine2")
	if chest_bone < 0:
		return
	var chest := skeleton.get_bone_global_pose(chest_bone)
	if weapon_id == "pistol" and not locomotion_active:
		# Stopped pistol carry stays level with the character, independent of the
		# rifle-idle chest twist; the right hand is posed forward by the grip solver.
		weapon_mount.transform = Transform3D(Basis(Vector3.UP, PI), chest.origin + Vector3(0.0, -0.08, -0.08))
	else:
		weapon_mount.transform = chest * Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, -0.08, -0.08))
	# O suporte da arma nunca tem escala (a pose do peito pode trazer resíduo numérico,
	# e WeaponProportions.apply lê a escala do pai ao trocar de arma).
	weapon_mount.transform.basis = weapon_mount.transform.basis.orthonormalized()
	if not armed or not is_instance_valid(bound_weapon):
		return
	if showcase_ready:
		_showcase_ready_mount()
		return
	if aim_weight > 0.001 and current_clip not in ["punch", "elbow_punch"]:
		_aim_mount()
	for side in ["Right", "Left"]:
		var source := bound_weapon.get_node_or_null(side + "Grip") as Marker3D
		if source:
			weapon_mount.get_node(side + "Grip").position = weapon_mount.to_local(source.global_position)
	var is_pistol := weapon_id == "pistol"
	# The chest is only a stable orientation reference. Anchor the weapon itself
	# to the animated trigger hand so it cannot sit at the torso origin; the
	# support hand is solved against rifles after this primary contact is set.
	var right_hand := Grip._bone(skeleton, "RightHand")
	var muzzle := bound_weapon.get_node_or_null("Muzzle") as Marker3D
	var trigger_grip := bound_weapon.get_node_or_null("RightGrip") as Marker3D
	var barrel_direction := Vector3.ZERO
	if muzzle != null and trigger_grip != null:
		barrel_direction = muzzle.global_position - trigger_grip.global_position
	if right_hand >= 0:
		var wrist_target: Vector3
		if is_pistol and barrel_direction.length_squared() > 0.000001:
			var shoulder_world := skeleton.to_global(skeleton.get_bone_global_pose(Grip._bone(skeleton, "RightArm")).origin)
			var chest_world := skeleton.to_global(chest.origin)
			var up_world := skeleton.global_basis.y.normalized()
			var lateral_world := shoulder_world - chest_world
			lateral_world -= up_world * lateral_world.dot(up_world)
			if lateral_world.length_squared() > 0.000001:
				lateral_world = lateral_world.normalized()
				var pistol_wrist_world := shoulder_world + lateral_world * 0.06 - up_world * 0.23 + barrel_direction.normalized() * 0.13
				wrist_target = skeleton.to_local(pistol_wrist_world)
			else:
				wrist_target = skeleton.get_bone_global_pose(right_hand).origin
		else:
			wrist_target = skeleton.get_bone_global_pose(right_hand).origin
		weapon_mount.position += wrist_target - Grip.wrist_target(skeleton, weapon_mount, "Right")
	# Keep the muzzle clear of the torso and hand bones, accounting for avatar scale.
	if barrel_direction.length_squared() > 0.000001:
		weapon_mount.global_position += barrel_direction.normalized() * (0.06 if is_pistol else 0.035)
	var grip_sides: Array[String] = ["Right"]
	# Com escudo a mão esquerda está no punho dele: a arma vai só na direita.
	if not is_pistol and not _shield_in_hand():
		grip_sides.append("Left")
	for iteration in range(8):
		var moved := false
		for side in grip_sides:
			var upper: int = Grip._bone(skeleton, side + "Arm")
			var lower: int = Grip._bone(skeleton, side + "ForeArm")
			var hand: int = Grip._bone(skeleton, side + "Hand")
			var origin: Vector3 = skeleton.get_bone_global_pose(upper).origin
			var target: Vector3 = Grip.wrist_target(skeleton, weapon_mount, side)
			var reach: float = skeleton.get_bone_rest(lower).origin.length() + skeleton.get_bone_rest(hand).origin.length() - 0.002
			if origin.distance_to(target) > reach:
				weapon_mount.position -= (target - origin).normalized() * (origin.distance_to(target) - reach)
				moved = true
		if not moved:
			break
	# The hand anchoring above only translates; re-aim from the final grip spot.
	if aim_weight > 0.001 and current_clip not in ["punch", "elbow_punch"]:
		_aim_mount()
	# Pistola baixa (sem mirar/atirar): arma desce para o lado do quadril.
	if is_pistol and _pistol_low > 0.001 and _reload_weight <= 0.001 and not _shield_in_hand():
		weapon_mount.transform = weapon_mount.transform.interpolate_with(_pistol_low_transform(), _smooth(_pistol_low))
	var reloading_hands := _reload_weight > 0.001 and not _shield_in_hand() and weapon_id != "bow"
	if reloading_hands:
		_reload_mount(is_pistol)
		if not "Left" in grip_sides:
			grip_sides.append("Left")
	# Com escudo, usa a pegada anatomica calibrada da postura de tiro;
	# a pegada antiga do fuzil girava o punho direito mais de 110 graus.
	if _shield_in_hand() or _stance > 0.001:
		var shoulder := skeleton.get_bone_global_pose(Grip._bone(skeleton, "RightArm")).origin
		var outward := Vector3(signf(shoulder.x), 0, 0)
		var front := _stance_axes().z
		var wrist := shoulder + outward * 0.04 - Vector3.UP * 0.16 + front * 0.36
		weapon_mount.position += wrist - _stance_wrist("Right")
		if aim_weight > 0.001:
			_aim_mount()
		_stance_hands(1.0)
		_close_shield_fingers(Grip._bone(skeleton, "RightHand"), "Right", true)
		return
	for side in grip_sides:
		Grip.solve(skeleton, weapon_mount, side, true)
	# Pistola: o corpo usa a locomoção sem arma, então o braço esquerdo já vem
	# solto do clipe (o _relax_left_arm era para o clipe de fuzil e, sobre o
	# idle sem arma, dobrava o braço para trás das costas).
	if not is_pistol:
		_clear_stock_from_arm()

# ------------------------------------------------------------ recarga ---
# Terceira pessoa (todos veem: o "rl" vai pela rede). A arma gira em volta da
# mão direita (deita de lado e baixa o cano, mostrando o encaixe do carregador)
# e a mão esquerda faz o caminho: tira o carregador, desce à cintura, traz o
# novo, encaixa e volta para a empunhadura. Tempos sobre RELOAD_SECONDS.
const RELOAD_SECONDS := 3.0 # player.gd ACTION_TIME: toda arma recarrega em 3 s
const RELOAD_FADE := 6.0 # 1/s
const RELOAD_ROLL := 0.55 # rad: arma deitada para o lado
const RELOAD_PITCH := 0.3 # rad: cano para baixo
## [segundo, ponto] da mão esquerda: grip = empunhadura de sempre (pistola: ao
## lado da mão direita), mag = encaixe do carregador, out = carregador puxado,
## belt = cintura esquerda.
const RELOAD_PATH := [[0.0, "grip"], [0.35, "mag"], [0.6, "out"], [1.15, "belt"], [1.45, "belt"], [2.0, "out"], [2.25, "mag"], [2.55, "mag"], [2.85, "grip"]]
var reloading := false
var _reload_time := 0.0
var _reload_weight := 0.0

func _update_reload(now: bool) -> void:
	if now and not reloading:
		_reload_time = 0.0
	reloading = now
	if now:
		_reload_time += _last_delta
	_reload_weight = move_toward(_reload_weight, 1.0 if now and armed else 0.0, _last_delta * RELOAD_FADE)

func _reload_mount(is_pistol: bool) -> void:
	var w := _smooth(_reload_weight)
	var right_grip := weapon_mount.get_node("RightGrip") as Marker3D
	var left_grip := weapon_mount.get_node("LeftGrip") as Marker3D
	var muzzle := bound_weapon.get_node_or_null("Muzzle") as Marker3D
	if muzzle == null:
		return
	var pivot := weapon_mount.transform * right_grip.position
	var barrel := (skeleton.to_local(muzzle.global_position) - pivot).normalized()
	var side := barrel.cross(Vector3.UP).normalized()
	# Inclina o corpo da arma em volta da mão que segura o gatilho.
	var turn := Basis(barrel, -RELOAD_ROLL * w) * Basis(side, -RELOAD_PITCH * w)
	weapon_mount.transform = Transform3D(turn, pivot - turn * pivot) * weapon_mount.transform
	barrel = turn * barrel
	var grip_point := weapon_mount.transform * left_grip.position
	if is_pistol:
		grip_point = pivot + barrel * 0.02 + Vector3(0, -0.05, 0) - side * 0.04
	var mag := pivot + barrel * (0.04 if is_pistol else 0.13) + Vector3(0, -0.11, 0)
	var points := {"grip": grip_point, "mag": mag, "out": mag + Vector3(0, -0.09, 0.02)}
	var hip := Grip._bone(skeleton, "LeftUpLeg")
	points["belt"] = skeleton.get_bone_global_pose(hip).origin + Vector3(0.0, 0.1, 0.12) if hip >= 0 else mag
	var target: Vector3 = points["grip"]
	var t := minf(_reload_time, RELOAD_SECONDS)
	for i in RELOAD_PATH.size() - 1:
		var a: Array = RELOAD_PATH[i]
		var b: Array = RELOAD_PATH[i + 1]
		if t >= float(a[0]) and t <= float(b[0]):
			var u := _smooth((t - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.001))
			target = (points[a[1]] as Vector3).lerp(points[b[1]], u)
			break
	# Pistola: a mão esquerda sai do lado do corpo (relaxada) e volta para ele.
	var rest: Vector3 = points["belt"] if is_pistol else grip_point
	left_grip.position = weapon_mount.transform.affine_inverse() * rest.lerp(target, w)

# Arma longa: o cotovelo direito vem do clipe e, em alguns corpos/armas, o
# antebraço caía em cima da linha da coronha (a coronha atravessava o braço).
# Testa o cotovelo cada vez mais para fora (e um pouco para baixo) até braço e
# antebraço ficarem a STOCK_CLEARANCE da coronha; a mão continua no cabo.
const STOCK_CLEARANCE := 0.085 # m: meia espessura da coronha + do antebraço
const STOCK_POLE_STEPS := [0.0, 0.25, 0.5, 0.8, 1.2, 1.8, 2.6]

func _clear_stock_from_arm() -> void:
	var muzzle := bound_weapon.get_node_or_null("Muzzle") as Marker3D
	var grip := bound_weapon.get_node_or_null("RightGrip") as Marker3D
	if muzzle == null or grip == null:
		return
	var back := grip.global_position - muzzle.global_position
	if back.length_squared() < 0.0001:
		return
	back = back.normalized()
	# Linha do cano/coronha (o cabo fica abaixo dela) até o fim da coronha.
	var length := float((bound_weapon.get_meta("dimensions_m", Vector3(0, 0, 0.8)) as Vector3).z)
	var stock_start := muzzle.global_position + back * back.dot(grip.global_position - muzzle.global_position)
	var stock_end := muzzle.global_position + back * length
	var upper := Grip._bone(skeleton, "RightArm")
	var fore := Grip._bone(skeleton, "RightForeArm")
	var hand := Grip._bone(skeleton, "RightHand")
	var chest := Grip._bone(skeleton, "Spine2")
	if _arm_clearance(upper, fore, hand, stock_start, stock_end) >= STOCK_CLEARANCE:
		return
	var shoulder := skeleton.get_bone_global_pose(upper).origin
	var elbow_now := skeleton.get_bone_global_pose(fore).origin - shoulder
	var lateral := shoulder - skeleton.get_bone_global_pose(chest).origin
	lateral.y = 0.0
	if lateral.length_squared() < 0.000001:
		return
	lateral = lateral.normalized() * elbow_now.length()
	var best_pole := elbow_now
	var best := -INF
	for step in STOCK_POLE_STEPS:
		var pole: Vector3 = elbow_now + (lateral + Vector3.DOWN * elbow_now.length() * 0.3) * float(step)
		Grip.solve(skeleton, weapon_mount, "Right", true, pole)
		var clearance := _arm_clearance(upper, fore, hand, stock_start, stock_end)
		if clearance > best:
			best = clearance
			best_pole = pole
		if clearance >= STOCK_CLEARANCE:
			return
	Grip.solve(skeleton, weapon_mount, "Right", true, best_pole)

## Menor distância (m, mundo) entre a coronha e o braço/antebraço direitos.
func _arm_clearance(upper: int, fore: int, hand: int, a: Vector3, b: Vector3) -> float:
	var shoulder := skeleton.to_global(skeleton.get_bone_global_pose(upper).origin)
	var elbow := skeleton.to_global(skeleton.get_bone_global_pose(fore).origin)
	var wrist := skeleton.to_global(skeleton.get_bone_global_pose(hand).origin)
	# O pulso encosta no cabo de propósito: o antebraço só conta do meio para trás.
	return minf(_segment_distance(shoulder, elbow, a, b), _segment_distance(elbow, elbow.lerp(wrist, 0.6), a, b))

static func _segment_distance(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3) -> float:
	var d1 := q1 - p1
	var d2 := q2 - p2
	var r := p1 - p2
	var a := d1.dot(d1)
	var e := d2.dot(d2)
	var f := d2.dot(r)
	var s := 0.0
	var t := 0.0
	if a < 0.0000001 and e < 0.0000001:
		return r.length()
	if a < 0.0000001:
		t = clampf(f / e, 0.0, 1.0)
	else:
		var c := d1.dot(r)
		if e < 0.0000001:
			s = clampf(-c / a, 0.0, 1.0)
		else:
			var b := d1.dot(d2)
			var denom := a * e - b * b
			s = clampf((b * f - c * e) / denom, 0.0, 1.0) if denom > 0.0000001 else 0.0
			t = (b * s + f) / e
			if t < 0.0:
				t = 0.0
				s = clampf(-c / a, 0.0, 1.0)
			elif t > 1.0:
				t = 1.0
				s = clampf((b - c) / a, 0.0, 1.0)
	return ((p1 + d1 * s) - (p2 + d2 * t)).length()

## Turn the mount so the barrel (-Z of the weapon model) points from the muzzle
## to the aim target, pivoting on the trigger grip so the hand stays put.
# ------------------------------------------------------------- vitrine ---
# Pose tática da vitrine (Cofre): "low ready". Coronha no ombro direito, cano
# à frente e um pouco para baixo, cruzando o corpo; as duas mãos na arma.
# A pistola fica no "compressed ready", com as duas mãos, junto ao peito.
var showcase_ready := false
const SHOWCASE_DOWN := deg_to_rad(30.0)   # cano abaixo da horizontal
const SHOWCASE_INWARD := deg_to_rad(8.0) # cano cruzando para a esquerda
## Vitrine mirando (Cofre: "Mirando"/"Atirando"): cano reto à frente, coronha
## no ombro (pistola: braços esticados na altura do ombro). Troca suave.
var showcase_aim := false
var _showcase_aim_weight := 0.0
## Coice do último tiro da vitrine: 1 no disparo, volta a 0 em ~0,15 s.
var _showcase_kick := 0.0
const SHOWCASE_KICK_RETURN := 7.0
## Quanto o cano sobe (rad) e a arma recua (m) no pico do coice.
const SHOWCASE_KICK := {"pistol": [0.30, 0.05], "smg": [0.10, 0.04], "rifle": [0.12, 0.045], "shotgun": [0.24, 0.07], "sniper": [0.20, 0.07]}

## Um tiro da vitrine: o cano sobe e a arma recua, depois volta sozinha.
func showcase_fire() -> void:
	_showcase_kick = 1.0

func showcase_kick() -> float:
	return _showcase_kick

func _showcase_ready_mount() -> void:
	var muzzle := bound_weapon.get_node_or_null("Muzzle") as Marker3D
	var grip := bound_weapon.get_node_or_null("RightGrip") as Marker3D
	var shoulder_bone := Grip._bone(skeleton, "RightArm")
	var chest_bone := Grip._bone(skeleton, "Spine2")
	if muzzle == null or grip == null or shoulder_bone < 0 or chest_bone < 0:
		return
	var is_pistol := weapon_id == "pistol"
	# Eixos do personagem no mundo (o modelo olha para +Z do esqueleto).
	var up := skeleton.global_basis.y.normalized()
	var forward := skeleton.global_basis.z.normalized()
	var left := up.cross(forward).normalized()
	var shoulder := skeleton.to_global(skeleton.get_bone_global_pose(shoulder_bone).origin)
	var chest := skeleton.to_global(skeleton.get_bone_global_pose(chest_bone).origin)
	var aim := _smooth(_showcase_aim_weight)
	var kick_profile: Array = SHOWCASE_KICK.get(weapon_id, SHOWCASE_KICK["rifle"])
	# Coice: sobe rápido e volta devagar (curva do quadrado do tempo restante).
	var kick := _showcase_kick * _showcase_kick
	var down := lerpf(SHOWCASE_DOWN * (1.4 if is_pistol else 1.0), 0.0, aim) - float(kick_profile[0]) * kick
	var inward := lerpf(SHOWCASE_INWARD * (1.6 if is_pistol else 1.0), deg_to_rad(2.0), aim)
	var barrel := (forward.rotated(up, inward)).rotated(left, down).normalized()
	# Base da arma: -Z no cano e +Y para cima (como _aim_mount entende a arma).
	var weapon_up := (up - barrel * barrel.dot(up)).normalized()
	var target := Basis(weapon_up.cross(-barrel).normalized(), weapon_up, -barrel)
	var local := weapon_mount.global_basis.inverse() * bound_weapon.global_basis
	weapon_mount.global_basis = target * local.orthonormalized().inverse()
	# Mão do gatilho: pistola na frente do peito; arma longa abaixo do ombro.
	var hand: Vector3
	if is_pistol:
		hand = chest + forward * 0.36 + left * 0.02 - up * 0.04
	else:
		# Arma longa (sniper, escopeta): mais à frente, senão a coronha entra no ombro.
		var length := float((bound_weapon.get_meta("dimensions_m", Vector3(0, 0, 0.8)) as Vector3).z)
		hand = shoulder + forward * (0.30 + maxf(length - 0.8, 0.0) * 0.5) - up * 0.22 - left * 0.02
	if aim > 0.001:
		var aimed: Vector3
		var shoulder_height := (shoulder - chest).dot(up)
		if is_pistol:
			# Braços esticados, pistola no meio do peito na altura do ombro.
			aimed = chest + forward * 0.46 + up * (shoulder_height - 0.03) + left * 0.01
		else:
			# Coronha no ombro (um pouco para dentro e à frente da cabeça do
			# úmero): a mão fica onde o cabo cai com a coronha encostada ali.
			var length := float((bound_weapon.get_meta("dimensions_m", Vector3(0, 0, 0.8)) as Vector3).z)
			# Fim da coronha na linha do cano (o cabo fica abaixo dela).
			var butt := muzzle.global_position - barrel * length
			var pocket := shoulder + left * 0.06 + forward * 0.07 + up * 0.02
			aimed = pocket + (grip.global_position - butt)
		hand = hand.lerp(aimed, aim)
	# Coice: a arma recua (e sobe um pouco) junto com o cano.
	hand += (-forward * float(kick_profile[1]) + up * float(kick_profile[1]) * 0.35) * kick
	weapon_mount.global_position += hand - grip.global_position
	for side in ["Right", "Left"]:
		var source := bound_weapon.get_node_or_null(side + "Grip") as Marker3D
		if source:
			weapon_mount.get_node(side + "Grip").position = weapon_mount.to_local(source.global_position)
	var sides: Array[String] = ["Right"]
	if bound_weapon.get_node_or_null("LeftGrip") != null:
		sides.append("Left")
	for side in sides:
		Grip.solve(skeleton, weapon_mount, side, true)
	if sides.size() == 1:
		_relax_left_arm()

func _aim_mount() -> void:
	var muzzle := bound_weapon.get_node_or_null("Muzzle") as Marker3D
	var grip := bound_weapon.get_node_or_null("RightGrip") as Marker3D
	if muzzle == null or grip == null:
		return
	# Two passes: turning the gun moves the muzzle a little.
	for pass_index in 2:
		var axis := -bound_weapon.global_basis.z
		var wanted := aim_target - muzzle.global_position
		if axis.length_squared() < 0.000001 or wanted.length_squared() < 0.25:
			return
		var turn := Quaternion(axis.normalized(), wanted.normalized())
		var angle := turn.get_angle()
		var limit := minf(1.0, MAX_AIM_CORRECTION / maxf(angle, 0.0001)) * aim_weight
		turn = Quaternion.IDENTITY.slerp(turn, limit)
		var pivot := grip.global_position
		var frame := weapon_mount.global_transform
		frame.basis = Basis(turn) * frame.basis
		frame.origin = pivot + Basis(turn) * (frame.origin - pivot)
		weapon_mount.global_transform = frame

func _relax_left_arm() -> void:
	var upper := Grip._bone(skeleton, "LeftArm")
	var hand := Grip._bone(skeleton, "LeftHand")
	var hips := Grip._bone(skeleton, "Hips")
	var chest := Grip._bone(skeleton, "Spine2")
	if upper < 0 or hand < 0 or hips < 0 or chest < 0:
		return
	var shoulder := skeleton.get_bone_global_pose(upper).origin
	var torso := skeleton.get_bone_global_pose(chest).origin
	var lateral := shoulder - torso
	lateral.y = 0.0
	if lateral.length_squared() < 0.0001:
		return
	lateral = lateral.normalized()
	var hip := skeleton.get_bone_global_pose(hips).origin
	var relaxed_wrist := hip + lateral * 0.28 + Vector3.UP * 0.18
	var relaxed_hand_basis := skeleton.get_bone_global_pose(hand).basis
	Grip.solve_to_target(skeleton, "Left", relaxed_wrist, relaxed_hand_basis)
