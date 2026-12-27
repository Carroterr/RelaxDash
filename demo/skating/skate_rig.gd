extends Skeleton2D

## 轮滑试作。每次只采样传入的动作时刻，不用节点的播放时钟，也不回写游戏状态。
const Motion := preload("res://demo/skating/skate_data.gd")
const Limb := preload("res://demo/skating/skate_limb.gd")
const DATA: Motion = preload("res://assets/characters/skating/rig.tres")
const PIXELS := 0.75

var torso: Bone2D
var head: Bone2D
var tuft: Bone2D
var arms: Array[Limb] = []
var legs: Array[Limb] = []
var _shirt: Sprite2D
var _collar: Sprite2D
var _face: Sprite2D
var _tuft_art: Sprite2D
var _shoes: Array[Sprite2D] = []
var _wheels: Array[Sprite2D] = []
var _motion := preload("res://demo/skating/skate_motion.gd").new()
var _pose: PackedFloat32Array
var _pulse := 0.0
var _mark := Vector2.ZERO
var _wave := false
var _wrist := Vector2.ZERO
var bottom := 0.0


func _init() -> void:
	name = "SkateRig"
	scale = Vector2.ONE * PIXELS
	torso = _bone(self, "Torso")
	torso.bone_angle = -PI * 0.5
	torso.length = 44
	head = _bone(torso, "Head")
	head.bone_angle = -PI * 0.5
	head.length = 84
	_face = _sprite(head, &"head", 15)
	_face.offset = Vector2(-98, -150)
	_face.scale = Vector2.ONE * DATA.head_scale
	tuft = _bone(head, "Sprout")
	tuft.bone_angle = -PI * 0.5
	tuft.length = 22
	_tuft_art = _sprite(tuft, &"sprout", 16)
	_sprite(torso, &"waist", 2)
	_shirt = _sprite(torso, &"shirt", 9)
	_collar = _sprite(torso, &"collar", 11)
	for i in 2:
		var side := "Left" if i == 0 else "Right"
		var arm := _chain(side, true)
		arms.append(arm)
		_sprite(arm.tip, &"hand", -1)
		var leg := _chain(side, false)
		legs.append(leg)
		var shorts := _sprite(leg, &"shorts", 1)
		shorts.rotation = -PI * 0.5
		var shoe := _sprite(leg.tip, &"shoe", 2)
		shoe.position = Vector2(0, 16)
		_shoes.append(shoe)
		for j in 2:
			_wheels.append(_sprite(leg.tip, &"wheel", 3))
	# 进入场景树前绑定统一静止姿势，首个动作可从任意相位开始。
	sample(&"g.auto", 0, 0)
	for bone: Bone2D in find_children("*", "Bone2D", true, false):
		bone.rest = bone.transform


func _bone(parent: Node, label: String, joint := Bone2D.new()) -> Bone2D:
	joint.name = label
	joint.set_autocalculate_length_and_angle(false)
	joint.length = 10
	joint.bone_angle = 0
	parent.add_child(joint)
	return joint


func _chain(side: String, arm: bool) -> Limb:
	var bone := Limb.new()
	_bone(torso, side + ("UpperArm" if arm else "Thigh"), bone)
	bone.sleeve = arm
	bone.lower = _bone(bone, side + ("Forearm" if arm else "Shin"))
	bone.tip = _bone(bone.lower, side + ("Hand" if arm else "Skate"))
	bone.tip.length = 8 if arm else 16
	if not arm:
		bone.tip.bone_angle = PI * 0.5
	return bone


func _sprite(parent: Bone2D, part: StringName, layer: int) -> Sprite2D:
	var image := Sprite2D.new()
	image.name = part
	image.centered = false
	image.offset = Vector2(-48, -60)
	image.z_index = layer
	if part != &"head":
		image.texture = DATA.parts[part]
	parent.add_child(image)
	return image


func reset_motion() -> void:
	_motion.reset()


func _point(index: int) -> Vector2:
	return Vector2(_pose[index], _pose[index + 1])


func sample(key: StringName, index: int, age_us: int, now_us := -1, remaining_us := -1) -> void:
	_pose = _motion.sample(key, index, age_us, now_us, remaining_us)
	torso.transform = Transform2D(_pose[2], _point(0))
	head.transform = torso.transform.affine_inverse() * Transform2D(_pose[5], _point(3))
	var yaw := _pose[6]
	var back := cos(yaw) < 0
	var near := 1 if sin(yaw) < 0 else 0
	_shirt.texture = DATA.parts[&"back" if back else &"shirt"]
	_collar.visible = not back
	_shirt.scale.x = 1 if near == 0 else -1
	_collar.scale.x = _shirt.scale.x
	_face.texture = DATA.heads[int(_pose[7])]
	tuft.transform = Transform2D(_pose[13], _point(11) * DATA.head_scale)
	_tuft_art.scale = Vector2(_pose[14], 1) * DATA.head_scale
	var lift0 := _pose[Motion.BODY + 11]
	var lift1 := _pose[Motion.BODY + Motion.SIDE + 11]
	bottom = -minf(lift0, lift1) * PIXELS
	for i in 2:
		var base := Motion.BODY + i * Motion.SIDE
		_arm(i, base, i == near, back)
		_leg(i, base, i == near)
	_pulse = _pose[10]
	var trailing := Motion.BODY
	if _pose[trailing + 10] > _pose[trailing + Motion.SIDE + 10]:
		trailing += Motion.SIDE
	_mark = Vector2(maxf(-100, _pose[trailing + 10] - 24), -_pose[trailing + 11] - 9)
	_wave = key.begins_with("h.")
	queue_redraw()


# 插值关节转角，始终沿上一级骨头的末端放置下一节，禁止把手拉到旧画稿的远端。
func _arm(i: int, base: int, near: bool, back: bool) -> void:
	var arm := arms[i]
	var upper := _pose[base + 2]
	var lower := _pose[base + 3]
	arm.transform = torso.transform.affine_inverse() * Transform2D(upper, _point(base))
	arm.length = _pose[base + 4]
	arm.lower.transform = Transform2D(lower - upper, Vector2(arm.length, 0))
	arm.lower.length = _pose[base + 5]
	arm.tip.transform = Transform2D(-lower, Vector2(arm.lower.length, 0))
	# 卷边压住手掌上端。转到背面，近臂放到发梢后方、卫衣前方。
	arm.z_index = (12 if back else 17) if near else 1
	if i == 0:
		_wrist = (torso.transform * arm.transform * arm.lower.transform * arm.tip.transform).origin
	arm.queue_redraw()


func _leg(i: int, base: int, near: bool) -> void:
	var thigh := legs[i]
	var hip := _point(base + 6)
	var knee := _point(base + 8)
	var tilt := _pose[base + 12]
	var width := _pose[base + 13]
	# 侧身换向的瞬间露出鞋头，鞋面宽度始终大于零。
	if absf(width) < 0.5:
		width = -0.5 if width < 0 else 0.5
	var left := -11.0 * width
	var right := 12.0 * width
	var low := maxf(left * sin(tilt), right * sin(tilt))
	var boot := Vector2(_pose[base + 10], -_pose[base + 11] - DATA.wheel_radius + cos(tilt) - low)
	var ankle := boot + Vector2(0, -16).rotated(tilt)
	var upper := (knee - hip).angle()
	var lower := (ankle - knee).angle()
	thigh.transform = torso.transform.affine_inverse() * Transform2D(upper, hip)
	thigh.length = hip.distance_to(knee)
	thigh.lower.transform = Transform2D(lower - upper, Vector2(thigh.length, 0))
	thigh.lower.length = knee.distance_to(ankle)
	thigh.tip.transform = Transform2D(tilt - lower, Vector2(thigh.lower.length, 0))
	thigh.z_index = 5 if near else 2
	_shoes[i].scale.x = width
	for j in 2:
		var wheel := _wheels[2 * i + j]
		wheel.position = Vector2(left if j == 0 else right, 15)
		wheel.rotation = _pose[9] + j * PI / 12
	thigh.queue_redraw()


func _draw() -> void:
	if _pulse > 0.01:
		draw_set_transform(_mark, 0, Vector2.ONE * _pulse)
		draw_polyline(PackedVector2Array([Vector2(0,-7), Vector2(-28,-12), Vector2(-48,-18)]), Color("ff709a"), 4, true)
		draw_line(Vector2(-6,2), Vector2(-37,-4), Color("ffdc70"), 5, true)
	if _wave:
		draw_set_transform(_wrist, 0, Vector2(-1 if _wrist.x < 0 else 1, 1))
		draw_polyline(PackedVector2Array([Vector2(14,4), Vector2(19,7), Vector2(22,13)]), Color("ff709a"), 4.4, true)
		draw_line(Vector2(15,-2), Vector2(21,1), Color("ffdc70"), 3.6, true)
