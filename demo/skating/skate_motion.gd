extends RefCounted

## 在相邻画稿之间采样，再从正在显示的关节姿态切入新动作。只使用去掉暂停的游玩时刻。
const Data := preload("res://demo/skating/skate_data.gd")
const TRACKS: Data = preload("res://assets/characters/skating/rig.tres")
const GROUND_US := 90_000
const AIR_US := 60_000
const WAVE_US := 55_000
const LEFT := Data.BODY
const RIGHT := Data.BODY + Data.SIDE
const ANGLES := [2, 5, 6, 9, 13, LEFT + 2, LEFT + 3, LEFT + 12, RIGHT + 2, RIGHT + 3, RIGHT + 12]

var _last_us := -1
var _action: StringName
var _from := PackedFloat32Array()
var _pose := PackedFloat32Array()
var _start_us := 0
var _span_us := 0
var _wave := Vector2.ZERO
var _next := 0
var _fraction := 0.0


func reset() -> void:
	_last_us = -1
	_span_us = 0
	_wave = Vector2.ZERO


func sample(key: StringName, index: int, age_us: int, now_us: int, remaining: int) -> PackedFloat32Array:
	var action := StringName(key.trim_prefix("w.").trim_prefix("h."))
	var delta := now_us - _last_us
	var continuous := _last_us >= 0 and delta >= 0 and delta < GROUND_US
	var grounded := action.begins_with("g.")
	var landing := continuous and grounded and _action.begins_with("a.")
	if not continuous or action != _action:
		_span_us = 0
		_wave = Vector2.ZERO
		if continuous:
			# 若前次过渡尚未结束，直接接住上一帧真正画出的姿势，不保存待播动作。
			_from = _pose
			_start_us = _last_us
			_span_us = GROUND_US if grounded else AIR_US
			if remaining >= 0:
				_span_us = mini(_span_us, maxi(1, remaining / 3))
		_action = action
	_last_us = now_us

	var ends: PackedInt64Array = TRACKS.ends[action]
	_next = index + 1
	if _next == ends.size():
		if action == &"g.auto":
			_next = 0
		elif action.begins_with("g.crouch."):
			_next = ends.bsearch(100_000, false)
		else:
			_next = index
	var begin := ends[index - 1] if index > 0 else 0
	_fraction = clampf(float(age_us - begin) / (ends[index] - begin), 0, 1)
	_pose = _read(action, index)
	if landing:
		_align_skates()

	# 轻摆和重摆是同一时刻的两种姿势。只改变姿态差值，主动作特别是转身角度照常向前走。
	var target := Vector2.ZERO
	if key.begins_with("w."):
		target = Vector2.RIGHT
	elif key.begins_with("h."):
		target = Vector2.DOWN
	_wave = _wave.move_toward(target, float(delta) / WAVE_US) if continuous else target
	if continuous and remaining >= 0 and remaining < WAVE_US:
		_wave = _wave.limit_length(float(remaining) / WAVE_US)
	if _wave.x > 0:
		_mix(_pose, _read("w." + action, index), _wave.x / maxf(0.00001, 1.0 - _wave.y))
	if _wave.y > 0:
		_mix(_pose, _read("h." + action, index), _wave.y)

	if _span_us > 0:
		var t := float(now_us - _start_us) / _span_us
		if t >= 1.0:
			_span_us = 0
		else:
			var yaw := _pose[6]
			var face := _pose[7]
			var pulse := _pose[10]
			_mix(_pose, _from, 1.0 - smoothstep(0.0, 1.0, t))
			_pose[10] = pulse
			_pose[7] = _turn_face(_pose[6], yaw, face, t)
	if grounded:
		# 把轮底校正也保存在过渡起点里，否则换支撑脚途中起跳会瞬间抬高双脚。
		var support := minf(_pose[LEFT + 11], _pose[RIGHT + 11])
		_pose[LEFT + 11] -= support
		_pose[RIGHT + 11] -= support
	return _pose


# 部分落地画稿把同一只轮鞋编在另一侧。按两脚的位置就近接续，避免原地穿脚。
func _align_skates() -> void:
	var old_gap := _from[LEFT + 10] - _from[RIGHT + 10]
	var new_gap := _pose[LEFT + 10] - _pose[RIGHT + 10]
	if old_gap * new_gap < 0:
		for i in range(6, Data.SIDE):
			var value := _from[LEFT + i]
			_from[LEFT + i] = _from[RIGHT + i]
			_from[RIGHT + i] = value


func _read(key: StringName, index: int) -> PackedFloat32Array:
	var track: PackedFloat32Array = TRACKS.poses[key]
	var offset := index * Data.STRIDE
	var next := _next * Data.STRIDE
	var result := track.slice(offset, offset + Data.STRIDE)
	for i in Data.STRIDE:
		result[i] = lerpf(track[offset + i], track[next + i], _fraction)
	for i in ANGLES:
		result[i] = lerp_angle(track[offset + i], track[next + i], _fraction)
	result[7] = track[offset + (8 if _fraction >= 0.5 else 7)]
	return result


func _mix(a: PackedFloat32Array, b: PackedFloat32Array, t: float) -> void:
	for i in Data.STRIDE:
		if i in ANGLES:
			a[i] = lerp_angle(a[i], b[i], t)
		else:
			a[i] = lerpf(a[i], b[i], t)


# 转到背面时恰好接招，按过渡中的实际朝向取已绘制的转面，避免身体还朝后而脸已瞬间转正。
func _turn_face(yaw: float, target: float, face: float, t: float) -> float:
	if absf(angle_difference(yaw, _from[6])) < 0.26 and t < 0.5:
		return _from[7]
	if absf(angle_difference(yaw, target)) < 0.26:
		return face
	var spin: PackedFloat32Array = TRACKS.poses[&"a.spin.free"]
	var best := PI
	var answer := face
	for i in range(0, spin.size() - Data.STRIDE, Data.STRIDE):
		var angle := spin[i + 6]
		var mid := lerp_angle(angle, spin[i + Data.STRIDE + 6], 0.5)
		for offset in 2:
			var distance := absf(angle_difference(yaw, angle if offset == 0 else mid))
			if distance < best:
				best = distance
				answer = spin[i + 7 + offset]
	return answer
