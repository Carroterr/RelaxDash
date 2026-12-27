extends Node2D

@export var foreground := false

const INK := Color("574d50")
var _angle := 0.0
var _strength := 0.0


func present(turns: float, strength: float) -> void:
	visible = strength > 0.0
	if not visible:
		return
	var angle := fposmod(turns, 1.0) * TAU
	if angle == _angle and strength == _strength:
		return
	_angle = angle
	_strength = clampf(strength, 0.0, 1.0)
	queue_redraw()


func _draw() -> void:
	# 两侧各留一个缺口，长短三笔随握把的转向错开摆动。
	var x := 12.0 * cos(_angle)
	var y := 5.0 * sin(_angle)
	if foreground:
		# 跟随转身原画里杆底的左右摆幅，在脚垫外侧收笔。
		var tip_x := 16.5 * sin(deg_to_rad(34.0) - _angle)
		_stroke(Vector2(52 + x, -42 + y), Vector2(93, -29), Vector2(72, -17 - y), Vector2(22 + tip_x, -15 - y), 3.2)
		_stroke(Vector2(58 - y, -12), Vector2(51, -7), Vector2(43, -5), Vector2(29 + tip_x * 0.6, -4), 2.6)
	else:
		_stroke(Vector2(-42 - y, -19), Vector2(-89, -22 + y), Vector2(-78, -39 + y), Vector2(-23 - x, -45 + y), 3.0)


func _stroke(a: Vector2, b: Vector2, c: Vector2, d: Vector2, width: float) -> void:
	var points := PackedVector2Array()
	for i in 13:
		points.append(a.bezier_interpolate(b, c, d, i / 12.0))
	draw_polyline(points, Color(INK, _strength), width, true)
