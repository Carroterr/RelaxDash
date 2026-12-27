extends Bone2D

## 大臂或大腿的局部坐标系。轮廓穿过实际的两节骨骼，肘、膝弯曲时没有拼接缝。
const INK := Color("292225")
const FABRIC := Color("8af2be")
const SKIN := Color("fff3df")

var lower: Bone2D
var tip: Bone2D
var sleeve := false


func _draw() -> void:
	if lower == null or tip == null:
		return
	var joint := lower.position
	var end := lower.transform * tip.position
	if sleeve:
		_sleeve(joint, end)
	else:
		var start := joint * 0.62
		var finish := joint.lerp(end, 0.47)
		var line := PackedVector2Array([Vector2.ZERO, start])
		_curve(line, joint, finish)
		line.append(end)
		draw_polyline(line, INK, 25, true)
		draw_polyline(line, SKIN, 15.5, true)


func _curve(points: PackedVector2Array, control: Vector2, end: Vector2) -> void:
	var start := points[-1]
	for i in range(1, 9):
		var t := i / 8.0
		points.append(start.lerp(control, t).lerp(control.lerp(end, t), t))


func _sleeve(elbow: Vector2, hand: Vector2) -> void:
	var angle := hand.angle()
	var bend := elbow.rotated(-angle)
	var reach := hand.length()
	# 短臂收紧时卷边只随前臂略微转动，否则外轮廓会折回袖管内部。
	var angle_cuff := clampf(atan2(-bend.y, reach - bend.x) * 0.74, -0.38, 0.38)
	var hem := Transform2D(angle_cuff, Vector2(reach, 0))
	var arch := minf(bend.x, reach - 16.0)
	var edge := PackedVector2Array([Vector2(-2, -9)])
	_curve(edge, Vector2(arch, bend.y * 1.24 - 21), hem * Vector2(-11, -11))
	edge.append(hem * Vector2(-10, 11))
	_curve(edge, Vector2(arch, bend.y * 1.24 + 22), Vector2(-3, 10))
	draw_set_transform(Vector2.ZERO, angle)
	draw_colored_polygon(edge, FABRIC)
	draw_polyline(edge, INK, 4.7, true)
	var cuff := PackedVector2Array([Vector2(-12, -11)])
	_curve(cuff, Vector2(-10, -15), Vector2(-5, -10))
	_curve(cuff, Vector2(-2, 1), Vector2(-6, 11))
	_curve(cuff, Vector2(-11, 15), Vector2(-12, 10))
	_curve(cuff, Vector2(-9, 0), Vector2(-12, -11))
	draw_set_transform(hand, angle + angle_cuff)
	draw_colored_polygon(cuff, FABRIC)
	draw_polyline(cuff, INK, 3.6, true)
