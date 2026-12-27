extends Node2D

## 地面与飞行共用的命中笔触。跟着角色移动，使用按下后经过的游玩时间，暂停时冻结。
const LIFE_US := 156_000
const INK := Color("39262c")
const GOLD := Color("ffe260")
const ROSE := Color("ff6896")
const MINT := Color("59ebc6")
var _stage := 0
var _progress := 0.0


func show_beat(stage: int, age_us: int) -> void:
	visible = stage > 0 and age_us >= 0 and age_us < LIFE_US
	if not visible:
		return
	_stage = stage
	_progress = float(age_us) / LIFE_US
	queue_redraw()


func _draw() -> void:
	# 跑道左边空间很窄，把火花放在行进方向。用轮廓和侧线区分四拍。
	var t := _progress
	var spread := 1.0 - (1.0 - t) ** 2
	var size := (0.72 + 0.32 * sin(PI * t)) * (1.0 - smoothstep(0.68, 1.0, t))
	if size < 0.04:
		return
	var p := Vector2(83 + 28 * spread, -102 - 32 * spread - (22 if _stage % 2 == 0 else 0))
	var color := ROSE if _stage % 2 == 0 else MINT
	_star(p, (15 + _stage * 2) * size, GOLD, 0.2 - 0.4 * t)
	if _stage >= 3:
		_star(p + Vector2(23, -21) * (0.55 + spread), 11 * size, color, 0.33)
	for i in range(2 + int(_stage == 4)):
		var ray := Vector2.RIGHT.rotated(-0.35 + i * 0.57)
		var start := p + ray * (16 + 16 * spread)
		var end := start + ray * (17 - i * 3) * size
		draw_line(start, end, INK, 7 * size, true)
		draw_line(start, end, color, 4 * size, true)


func _star(at: Vector2, radius: float, fill: Color, angle: float) -> void:
	var shape := PackedVector2Array()
	for point in [Vector2(0, -1.2), Vector2(0.28, -0.25), Vector2(1.0, -0.05), Vector2(0.25, 0.24),
			Vector2(0.02, 1.1), Vector2(-0.24, 0.25), Vector2(-1.0, 0), Vector2(-0.3, -0.25)]:
		shape.append(at + point.rotated(angle) * radius)
	draw_colored_polygon(shape, fill)
	shape.append(shape[0])
	draw_polyline(shape, INK, radius * 0.19, true)
