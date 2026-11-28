extends SceneTree
const Grip = preload("res://scripts/characters/swat_grip.gd")
var failures := 0
var reasons := {}
func _initialize() -> void:
    run.call_deferred()
func check(ok: bool, key: String) -> void:
    if not ok:
        failures += 1
        reasons[key] = int(reasons.get(key, 0)) + 1
func run() -> void:
    root.get_node("Net").set_process(false)
    for character in ["atacante", "defensor"]:
        var avatar: Node3D = load("res://scenes/characters/%s.tscn" % character).instantiate()
        root.add_child(avatar)
        await process_frame
        avatar.call("set_armed", false)
        var skeleton: Skeleton3D = avatar.get("skeleton")
        for item in ["club", "stone_knife", "stone_axe"]:
            for action in ["hold", "swing"]:
                avatar.call("set_action", action, item)
                avatar.call("set_shield", "wood_shield", true)
                var max_right_wrist := 0.0
                for frame in 40:
                    avatar.call("animate", 1.0 / 60.0, 0.0, false, false, false, false, false)
                    await process_frame
                    var shield: Node3D = avatar.get("_shield")
                    check(shield != null and shield.visible, character + " " + item + " " + action + " shield visible")
                    if shield == null or not shield.visible:
                        continue
                    var hand := skeleton.get_bone_global_pose(Grip._bone(skeleton, "LeftHand"))
                    check(shield.transform.origin.distance_to(hand.origin) < 0.16, character + " " + item + " left contact")
                    for side in ["Left", "Right"]:
                        hand = skeleton.get_bone_global_pose(Grip._bone(skeleton, side + "Hand"))
                        var elbow := skeleton.get_bone_global_pose(Grip._bone(skeleton, side + "ForeArm")).origin
                        var fingers := hand.basis * skeleton.get_bone_rest(Grip._bone(skeleton, side + "HandMiddle1")).origin.normalized()
                        var angle := rad_to_deg((hand.origin - elbow).angle_to(fingers))
                        if side == "Right": max_right_wrist = maxf(max_right_wrist, angle)
                        check(angle < (35.0 if side == "Left" else 70.0), character + " " + item + " " + action + " " + side + " wrist")
                print("MELEE HANDS %s %s %s right_wrist_max=%.1f" % [character, item, action, max_right_wrist])
        avatar.queue_free()
        await process_frame
    print("SHIELD MELEE HANDS: ", "PASS" if failures == 0 else "FAIL", " failures=", failures, " reasons=", reasons)
    quit(0 if failures == 0 else 1)
