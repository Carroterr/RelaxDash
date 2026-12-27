extends Node2D

## 预览专用。直接连接实际骨骼的关节点，切换显示不参与动作采样。
const Rig := preload("res://demo/skating/skate_rig.gd")
const INK := Color("36272b")
const COLORS := [Color("63e7c8"), Color("ff8199")]
var rig: Rig


func _draw() -> void:
	if not is_instance_valid(rig) or not rig.is_visible_in_tree():
		return
	var waist := to_local(rig.torso.global_position)
	var neck := to_local(rig.head.global_position)
	_link(waist, neck, Color("ffda69"))
	var root := to_local(rig.tuft.global_position)
	_link(root, to_local(rig.tuft.to_global(Vector2(0, -rig.tuft.length))), Color("ff8199"))
	for side in 2:
		for chain in [rig.legs[side], rig.arms[side]]:
			var start := to_local(chain.global_position)
			var joint := to_local(chain.lower.global_position)
			var tip := to_local(chain.tip.global_position)
			_link(waist if chain == rig.legs[side] else neck, start, COLORS[side])
			_link(start, joint, COLORS[side])
			_link(joint, tip, COLORS[side])


func _link(a: Vector2, b: Vector2, color: Color) -> void:
	draw_line(a, b, INK, 5.4, true)
	draw_line(a, b, color, 2.7, true)
	for p in [a, b]:
		draw_circle(p, 4.2, INK, true, -1, true)
		draw_circle(p, 2.45, color, true, -1, true)
