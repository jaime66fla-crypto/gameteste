extends SceneTree
## Corrida com arma: transporte, transição para mira e primeiro tiro.
## Dois personagens × quatro armas longas × 30/60/120 FPS.
## godot --headless --path godot --quit-after 3000 --script res://tests/armed_run_carry.gd
const Grip = preload("res://scripts/characters/swat_grip.gd")
var failures := 0
var checks := 0
var scene: Node3D
var player: CharacterBody3D
var avatar: Node3D
func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL "+label)
func _initialize() -> void:
	run.call_deferred()
func hand(sk: Skeleton3D, side: String) -> Vector3:
	return sk.to_global(sk.get_bone_global_pose(Grip._bone(sk,side+"Hand")).origin)
func direction() -> Vector3:
	return -(avatar.get("bound_weapon") as Node3D).global_basis.z.normalized()
func tick(dt: float, ready: bool, speed: float=4.3) -> void:
	avatar.call("set_weapon_ready",ready)
	avatar.call("set_aim_target",Vector3(0,1.4,-30),ready)
	avatar.call("animate",dt,1.0,speed>6.0,false,ready,false,false,Vector2(0,-1),Vector3(0,0,-speed))
func run() -> void:
	for character in ["atacante","defensor"]:
		scene=Node3D.new()
		root.add_child(scene)
		current_scene=scene
		player=load("res://scripts/player.gd").new()
		player.set("character_id",character)
		scene.add_child(player)
		player.set_physics_process(false)
		Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
		avatar=player.get("humanoid_avatar")
		await process_frame
		var sk: Skeleton3D=avatar.get("skeleton")
		for weapon in ["smg","rifle","shotgun","sniper"]:
			player.call("_equip_weapon",weapon)
			for fps in [30,60,120]:
				var dt:=1.0/float(fps)
				for frame in fps: tick(dt,false)
				var worst_grip:=0.0
				var neck_clearance:=INF
				var head_clearance:=INF
				for frame in fps:
					tick(dt,false)
					for side in ["Left","Right"]:
						var wrist: Vector3=sk.to_global(avatar.call("_stance_wrist",side))
						worst_grip=maxf(worst_grip,hand(sk,side).distance_to(wrist))
					var gun: Node3D=avatar.get("bound_weapon")
					var muzzle: Marker3D=gun.get_node("Muzzle")
					var length: float=(gun.get_meta("dimensions_m") as Vector3).z
					var stock:=muzzle.global_position-direction()*length
					var neck:=sk.to_global(sk.get_bone_global_pose(Grip._bone(sk,"Neck")).origin)
					neck_clearance=minf(neck_clearance,stock.distance_to(neck))
					var head:=sk.to_global(sk.get_bone_global_pose(Grip._bone(sk,"Head")).origin)
					head_clearance=minf(head_clearance,stock.distance_to(head))
				check(worst_grip<0.012,"%s %s %d FPS grip %.4f m"%[character,weapon,fps,worst_grip])
				check(direction().y < -0.25 and direction().y > -0.9,"%s %s %d FPS carry pitch"%[character,weapon,fps])
				# Approximate neck radius 4 cm + stock half-width 2.5 cm + 1.5 cm margin.
				# Head radius 9 cm + stock 2.5 cm + 1.5 cm margin is checked separately.
				check(head_clearance > 0.13,"%s %s %d FPS stock clears head %.3f m"%[character,weapon,fps,head_clearance])
				check(neck_clearance > 0.08,"%s %s %d FPS stock clears neck %.3f m"%[character,weapon,fps,neck_clearance])
				var previous_hand:=hand(sk,"Right")
				var previous_barrel:=direction()
				var max_step:=0.0
				var max_turn:=0.0
				for frame in ceili(0.3/dt):
					tick(dt,true)
					max_step=maxf(max_step,previous_hand.distance_to(hand(sk,"Right")))
					max_turn=maxf(max_turn,rad_to_deg(previous_barrel.angle_to(direction())))
					previous_hand=hand(sk,"Right")
					previous_barrel=direction()
				check(absf(direction().y)<0.15,"%s %s %d FPS aimed after transition"%[character,weapon,fps])
				check(max_step < 7.5*dt,"%s %s %d FPS smooth hands %.3f m/frame"%[character,weapon,fps,max_step])
				check(max_turn < 900.0*dt,"%s %s %d FPS smooth muzzle %.1f deg/frame"%[character,weapon,fps,max_turn])
				for frame in ceili(0.4/dt): tick(dt,false)
				avatar.call("set_aim_target",Vector3(0,1.4,-30),true)
				tick(dt,true) # primeiro disparo durante a transição, ainda com postura parcial
				avatar.call("raise_weapon_now")
				check(absf(direction().y)<0.15,"%s %s first shot already raised"%[character,weapon])
				print("MEASURE %s %s %d FPS grip %.4f mm, transition %.3f m/frame, %.1f deg/frame, neck clearance %.3f m"%[character,weapon,fps,worst_grip*1000,max_step,max_turn,neck_clearance])
		# Switching to pistol during carry must restore natural right-arm transport.
		player.call("_equip_weapon","rifle")
		for frame in 60: tick(1.0/60,false)
		player.call("_equip_weapon","pistol")
		tick(1.0/60,false)
		check(float(avatar.get("_pistol_low"))>0.0,"pistol keeps its existing low-carry animation")
		scene.queue_free()
		await process_frame
		await process_frame
	print("ARMED RUN MATRIX: %d checks, %d failures"%[checks,failures])
	quit(1 if failures else 0)
