extends SceneTree

## 将 Godot 的实际骨骼逐项与帧表对齐，额外采样各段中点和最后一微秒。
const Actor := preload("res://demo/xiaopai.tscn")
const Pose := preload("res://demo/skating/skate_pose.gd")
const Rig := preload("res://demo/skating/skate_rig.gd")
const Frames := preload("res://assets/characters/skating/frames.tres")
var failures := 0
var samples := 0
var peak := 0.0
var ground_error := 0.0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, message: String) -> void:
	if not ok:
		if failures < 6:
			push_error(message)
		failures += 1


func _position(rig: Rig, bone: Bone2D) -> Vector2:
	return rig.to_local(bone.global_position)


func _verify(pose: Pose, key: StringName, index: int, us: int) -> void:
	pose._select(key, us)
	var rig := pose.rig
	_check(pose.has_art() and pose.frame_index == index, "%s @ %d 时间边界" % [key, us])
	var lowest := -INF
	for i in 2:
		var arm := rig.arms[i]
		var a := _position(rig, arm)
		var e := _position(rig, arm.lower)
		var w := _position(rig, arm.tip)
		peak = maxf(peak, a.distance_to(w))
		_check(absf(a.distance_to(e) - 21) < 0.001 and absf(e.distance_to(w) - 19) < 0.001,
			"%s @ %d 手臂骨长" % [key, us])
		_check(w.y <= rig.torso.position.y + 0.1, "%s @ %d 手掌低于髋部" % [key, us])
		for j in 2:
			var wheel := rig._wheels[2 * i + j]
			lowest = maxf(lowest, rig.to_local(wheel.global_position).y + Rig.DATA.wheel_radius)
	if key.begins_with("g."):
		ground_error = maxf(ground_error, absf(lowest))
		_check(absf(lowest) < 0.001, "%s @ %d 轮鞋失去支撑" % [key, us])
	_check(absf(lowest * Rig.PIXELS - rig.bottom) < 0.001, "%s @ %d 轮底高度" % [key, us])
	samples += 1


func _run() -> void:
	var actor := Actor.instantiate()
	actor.use_skeleton = true
	root.add_child(actor)
	actor.position = Vector2(56, 472)
	actor.scale = Vector2.ONE * 0.47
	var still := {"action":"auto", "phase":0.25}
	actor.show_skates(still)
	var pose: Pose = actor.get_node("SkatePose")
	_check(pose.use_skeleton and pose.rig is Skeleton2D and pose.rig.get_bone_count() == 15, "对照骨架")
	for i in pose.rig.get_bone_count():
		var bone := pose.rig.get_bone(i)
		_check(bone.rest.is_finite() and absf(bone.rest.determinant()) > 0.99, "初始姿势 " + bone.name)
	var count := 0
	for key in Frames.get_animation_names():
		var start := 0
		var ends: PackedInt64Array = Rig.DATA.ends[key]
		var track: PackedFloat32Array = Rig.DATA.poses[key]
		_check(ends.size() == Frames.get_frame_count(key) and track.size() == ends.size() * Rig.Motion.STRIDE,
			"动作数量 " + key)
		for index in ends.size():
			var duration := roundi(Frames.get_frame_duration(key, index) * 1e6 / Frames.get_animation_speed(key))
			_check(start + duration == ends[index], "时长 " + key)
			for time in [start, start + (duration >> 1), ends[index] - 1]:
				_verify(pose, key, index, time)
			count += 1
			start = ends[index]
	_check(Rig.DATA.poses.size() == Frames.get_animation_names().size(), "不允许孤立动作")
	pose._select(&"g.auto", 0)
	var initial := pose.rig.head.global_transform
	var frame := pose.frame_index
	pose._select(&"g.auto", 18_000)
	_check(frame == pose.frame_index and not initial.is_equal_approx(pose.rig.head.global_transform), "两帧间骨骼持续移动")
	var mid := pose.rig.head.global_transform
	await process_frame
	_check(mid.is_equal_approx(pose.rig.head.global_transform), "没有动作步进时骨骼保持静止")
	actor.show_skates(still)
	var wrist := pose.rig.arms[0].tip.global_position
	var index := pose.frame_index
	actor.use_skeleton = false
	actor.show_skates(still)
	_check(pose.has_art() and not pose.rig.visible and pose.frame_index == index, "切换到对照帧")
	actor.use_skeleton = true
	actor.show_skates(still)
	_check(pose.has_art() and wrist.is_equal_approx(pose.rig.arms[0].tip.global_position), "原时刻恢复骨骼")
	actor.force_mode(0)
	_check(not pose.rig.is_visible_in_tree() and not pose.has_art(), "退出轮滑隐藏全部骨骼")
	actor.free()
	print("SKELETON_KEYS=", count, " SAMPLES=", samples, " PEAK_REACH=", peak, " GROUND_ERROR=", ground_error, " FAILURES=", failures)
	quit(1 if failures else 0)
