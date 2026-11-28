extends SceneTree
const Grip = preload("res://scripts/characters/swat_grip.gd")
const Weapons = preload("res://scripts/weapons/WeaponProportions.gd")
var failures := 0
var samples := 0
var reasons := {}
func fail(reason: String) -> void:
	if not reasons.has(reason):
		reasons[reason] = 0
	reasons[reason] += 1
	failures += 1
func _initialize() -> void:
	_run.call_deferred()
func _p(s: Skeleton3D, n: String) -> Vector3:
	return s.get_bone_global_pose(Grip._bone(s, n)).origin
func _run() -> void:
	for character in ["atacante", "defensor"]:
		var avatar: Node3D = load("res://scenes/characters/" + character + ".tscn").instantiate()
		root.add_child(avatar)
		await process_frame
		var s: Skeleton3D = avatar.get("skeleton")
		var weapon := Node3D.new()
		(avatar.get("weapon_mount") as Node3D).add_child(weapon)
		var model := Weapons.create_model("rifle")
		weapon.add_child(model)
		Weapons.apply(weapon, "rifle", model)
		avatar.call("configure_weapon", "rifle")
		avatar.call("bind_weapon", weapon)
		for armed in [false, true]:
			avatar.call("set_armed", armed)
			for id in ["wood_shield", "tactical_shield"]:
				for raised in [false, true, false]:
					avatar.call("set_shield", id, raised)
					var previous_hand := Vector3.ZERO
					for frame in 100:
						avatar.call("animate", 1.0 / 60.0, 1.0 if frame > 50 else 0.0, false, false, false, false, false, Vector2(0,-1), Vector3(0,0,-2) if frame > 50 else Vector3.ZERO)
						await process_frame
						if frame < 1:
							continue
						var shoulder := _p(s, "LeftArm")
						var elbow := _p(s, "LeftForeArm")
						var hand := s.get_bone_global_pose(Grip._bone(s, "LeftHand"))
						var fingers := hand.basis * s.get_bone_rest(Grip._bone(s,"LeftHandMiddle1")).origin.normalized()
						var wrist_degrees := rad_to_deg((hand.origin-elbow).angle_to(fingers))
						var left := signf(shoulder.x)
						samples += 1
						var shield: Node3D = avatar.get("_shield")
						if shield.transform.origin.distance_to(hand.origin) > 0.16:
							fail("attachment")
						if previous_hand != Vector3.ZERO and hand.origin.distance_to(previous_hand) > 0.08:
							fail("transition")
							print("TRANSITION %s %s armed=%s guard=%s frame=%d step=%.3f" % [character,id,armed,raised,frame,hand.origin.distance_to(previous_hand)])
						previous_hand = hand.origin
						if armed:
							var marker := weapon.get_node("RightGrip") as Marker3D
							if Grip.palm_position(s,"Right").distance_to(marker.global_position) > 0.05:
								fail("right grip")
						if frame in [30,60,90]:
							print("POSE %s %s armed=%s raised=%s frame=%d wrist=%.1f elbow_out=%.3f elbow_back=%.3f" % [character,id,armed,raised,frame,wrist_degrees,(elbow.x-shoulder.x)*left,elbow.z-shoulder.z])
						if wrist_degrees > 35.0 or (elbow.x-shoulder.x)*left < -0.025 or elbow.z < shoulder.z - 0.08:
							fail("wrist/elbow")
		await _weapon_audit(avatar, s, weapon, character)
		avatar.queue_free()
		await process_frame
	print("SHIELD_POSE_REGRESSION samples=%d failures=%d reasons=%s" % [samples, failures, reasons])
	quit(1 if failures else 0)
func _weapon_audit(avatar: Node3D, s: Skeleton3D, old_weapon: Node3D, character: String) -> void:
	avatar.call("bind_weapon", null)
	old_weapon.queue_free()
	await process_frame
	for id in ["pistol", "rifle", "smg", "shotgun", "sniper"]:
		var weapon := Node3D.new()
		(avatar.get("weapon_mount") as Node3D).add_child(weapon)
		var model := Weapons.create_model(id)
		weapon.add_child(model)
		Weapons.apply(weapon, id, model)
		avatar.call("configure_weapon", id)
		avatar.call("bind_weapon", weapon)
		avatar.call("set_armed", true)
		avatar.call("set_weapon_ready", true)
		for state in ["none", "carry", "guard", "aim"]:
			avatar.call("set_shield", "" if state == "none" else "wood_shield", state in ["guard", "aim"])
			avatar.call("set_aim_target", Vector3(0,1.4,-5), state == "aim")
			var max_gap := 0.0
			var max_wrist := 0.0
			var previous_right := _p(s, "RightHand")
			var max_step := 0.0
			for frame in 90:
				avatar.call("animate", 1.0/60.0, 1.0 if frame > 50 else 0.0, false,false,false,false,false,Vector2(0,-1),Vector3(0,0,-2) if frame > 50 else Vector3.ZERO)
				await process_frame
				var right_position := _p(s, "RightHand")
				var step := right_position.distance_to(previous_right)
				max_step = maxf(max_step, step)
				if step > 0.08:
					fail("firearm hand jump")
				previous_right = right_position
				var gap := Grip.palm_position(s,"Right").distance_to((weapon.get_node("RightGrip") as Marker3D).global_position)
				var hand := s.get_bone_global_pose(Grip._bone(s,"RightHand"))
				var fingers := hand.basis * s.get_bone_rest(Grip._bone(s,"RightHandMiddle1")).origin.normalized()
				var wrist := rad_to_deg((hand.origin - _p(s,"RightForeArm")).angle_to(fingers))
				max_gap = maxf(max_gap,gap)
				max_wrist = maxf(max_wrist,wrist)
				if gap > 0.01 or wrist > (55.0 if state == "none" else 35.0):
					fail("firearm wrist/contact")
			print("WEAPON_AUDIT %s %s shield=%s max_palm_gap=%.4fm max_wrist=%.1fdeg max_step=%.4fm" % [character,id,state,max_gap,max_wrist,max_step])
		avatar.call("bind_weapon", null)
		weapon.queue_free()
		await process_frame