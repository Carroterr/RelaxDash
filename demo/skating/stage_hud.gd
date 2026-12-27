extends Control

## 只读当前姿态和已结算的分数，所有动效跟随外部传入的游玩时间。
const INK := Color("30232a")
const GOLD := Color("ffcf5f")
const ROSE := Color("ff759f")
const LOSS := Color("b52741")
const POP_US := 250_000
const LOSS_US := 740_000
const STAR := [
	Vector2(-0.03, -1), Vector2(0.28, -0.32), Vector2(1, -0.24),
	Vector2(0.48, 0.24), Vector2(0.61, 0.92), Vector2(0, 0.58),
	Vector2(-0.69, 0.89), Vector2(-0.5, 0.18), Vector2(-1, -0.34), Vector2(-0.31, -0.39),
]

var _stage := 0
var _caption := ""
var _score := 0
var _time_us := 0
var _pop_at := -1
var _loss_at := -1
var _loss := 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func reset() -> void:
	_stage = 0
	_caption = ""
	_score = 0
	_time_us = 0
	_pop_at = -1
	_loss_at = -1
	_loss = 0
	accessibility_name = ""
	queue_redraw()


func present(stage: int, caption: String, score: int, time_us: int) -> void:
	if time_us < _time_us:
		reset()
	var changed := stage != _stage or caption != _caption
	if changed:
		if _stage > 0 and stage != _stage:
			_pop_at = time_us
		_stage = stage
		_caption = caption
		accessibility_name = "第 %d 档，%s" % [stage, caption]

	# 同一时刻可能先结算闲置，随后收到有效输入。只展示最终实际扣除的分数。
	if score != _score and (score < _score or _loss_at == time_us):
		_loss = _score - score + (_loss if _loss_at == time_us else 0)
		_loss_at = time_us if _loss > 0 else -1
		changed = true
	_score = score
	_time_us = time_us
	if not changed and _pop_at < 0 and _loss_at < 0:
		return
	if time_us - _pop_at >= POP_US:
		_pop_at = -1
	if time_us - _loss_at >= LOSS_US:
		_loss_at = -1
	queue_redraw()


func _draw() -> void:
	if _stage == 0:
		return
	var font := get_theme_default_font()
	# 星位固定，二档切换轮滑和跳跳杆时只改变文字，不重复播放升档动效。
	for i in 4:
		_draw_star(i + 1, Vector2(104 + 24 * i, 30))
	var width := font.get_string_size(_caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	var half := roundf(width * 0.5) + 3
	draw_line(Vector2(218 - half, 36), Vector2(218 + half, 34), Color("ffdb83"), 5.5, true)
	draw_string(font, Vector2(191, 35), _caption, HORIZONTAL_ALIGNMENT_CENTER, 54, 15, INK)

	if _loss_at >= 0:
		var t := float(_time_us - _loss_at) / LOSS_US
		var y := 75 + roundf(11.0 * (1.0 - (1.0 - t) ** 2))
		var color := Color(LOSS, 1.0 - smoothstep(0.56, 1.0, t))
		draw_string(font, Vector2(250, y), "−%d" % _loss, HORIZONTAL_ALIGNMENT_RIGHT, 85, 16, color)


func _draw_star(rank: int, center: Vector2) -> void:
	var current := rank == _stage
	var earned := rank <= _stage
	var radius := 9.0 if current else 7.0
	var angle := -0.12 if rank % 2 else 0.09
	if current and _pop_at >= 0:
		var pulse := sin(PI * float(_time_us - _pop_at) / POP_US)
		center.y -= 1.5 * pulse
		radius += 1.2 * pulse
		angle -= 0.17 * pulse
	var edge := PackedVector2Array()
	for point: Vector2 in STAR:
		edge.append(center + point.rotated(angle) * radius)
	var fill := ROSE if current else GOLD
	draw_colored_polygon(edge, fill if earned else Color("fff9ee"))
	edge.append(edge[0])
	draw_polyline(edge, INK if earned else Color("b19785"), 1.9 if current else 1.5, true)
	if current:
		draw_line(center + Vector2(-3, -1), center + Vector2(0, -3), Color.WHITE, 1.8, true)
