extends Control

## 只读曲库拍点、歌时、按住时长和已结算的输入记录。提示层不接收输入，也没有独立计时器。
const Judge := preload("res://demo/skating/beat_judge.gd")
const Ground := preload("res://demo/skating/skate_ground.gd")
const Ink := preload("res://demo/skating/beat_ink.gd")
const LOOKAHEAD_US := 900_000
const EXIT_US := 2 * Judge.WINDOW_US
const RADIUS := 18.0
const PAPER := Color("fffaf0")
const TRACK := Color("b3978b")
const OUTLINE := Color("30232a")

var _beats := PackedInt64Array()
var _song_us := 0
var _first := 0
var _seen := 0
var _claimed_us := -1
var _flash_us := -1
var _in_window := false
var _held_us := -1
var _release_target_us := -1
var _release_hit := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	hide()


func reset(beats: PackedInt64Array) -> void:
	dismiss()
	_beats = beats
	_claimed_us = -1
	_seen = 0


func dismiss() -> void:
	hide()
	_in_window = false
	_flash_us = -1
	_seen = -1
	_held_us = -1
	_release_target_us = -1
	_release_hit = false


func present(song_us: int, history: Array[Dictionary], held_us := -1) -> void:
	if _beats.is_empty() or song_us < 0 or song_us < _beats[0] - LOOKAHEAD_US \
			or song_us > _beats[-1] + Judge.WINDOW_US + Ink.LIFE_US:
		dismiss()
		return
	_song_us = song_us
	_held_us = held_us
	_read_hits(history)
	# 用整数时间判断亮起区间。过线后保留一小段淡出的尾迹。
	_first = _beats.bsearch(song_us - EXIT_US)
	var current := _beats.bsearch(song_us - Judge.WINDOW_US)
	if current < _beats.size() and _beats[current] == _claimed_us:
		current += 1
	# 未满长按时长，松开尚不能得分。长按跨过一拍后自动指向下一拍，不代替玩家结算。
	_release_target_us = _beats[current] if held_us >= Ground.HOLD_US and current < _beats.size() else -1
	_in_window = (held_us < 0 or _release_target_us >= 0) and current < _beats.size() \
			and _beats[current] <= song_us + Judge.WINDOW_US
	show()
	queue_redraw()


func _read_hits(history: Array[Dictionary]) -> void:
	# 恢复显示时只认领已得分的拍点，不重播暂停前或关闭期间的星光。
	for i in range(history.size() - 1, maxi(0, _seen) - 1, -1):
		var entry := history[i]
		if _song_us - entry.song_us > Judge.WINDOW_US + EXIT_US:
			break
		if entry.delta > 0:
			_claimed_us = entry.beat_us
			if _seen >= 0:
				_flash_us = entry.song_us
				_release_hit = entry.get("kind") == "release"
			break
	_seen = history.size()
	if _song_us - _flash_us >= Ink.LIFE_US:
		_flash_us = -1
		_release_hit = false


## 给气球上浮和松开时抬起的手指留出间隔。所有阶段固定在同一位置。
func target_position() -> Vector2:
	return Vector2(roundf(size.x * 0.5) - 68, 124)


func _draw() -> void:
	# 横移一个半径恰好需要半个判定窗口。拍点中心接触圆圈外缘时亮起，正拍重合。
	var center := target_position()
	draw_set_transform(center)
	for i in 12:
		var x := 22 + i * 14
		draw_line(Vector2(x, 0), Vector2(x + 7, 0), Color(TRACK, 1.0 - 0.07 * i), 2.3, true)
	if _held_us > 0:
		_draw_hold()
	var won := _flash_us >= 0 and _song_us >= _flash_us
	var checked := won and not _in_window
	var fill := Ink.MINT if checked else (Ink.GOLD if _in_window else PAPER)
	_disc(Vector2.ZERO, RADIUS, fill, 3.2)
	if checked:
		draw_polyline(PackedVector2Array([Vector2(-8, 0), Vector2(-2, 6), Vector2(9, -7)]),
				OUTLINE, 4.0, true)
	else:
		draw_circle(Vector2.ZERO, 2.8, TRACK, true, -1, true)
	var tap := 0.0
	for i in range(_first, _beats.size()):
		var distance := _beats[i] - _song_us
		if distance > LOOKAHEAD_US:
			break
		if _beats[i] != _claimed_us or won:
			tap = maxf(tap, 1.0 - smoothstep(0.0, 145_000.0, absi(distance)))
		if _beats[i] == _claimed_us:
			continue
		var x := distance * RADIUS / Judge.WINDOW_US
		var scale := smoothstep(-EXIT_US, -Judge.WINDOW_US, distance) \
				* (1.0 - smoothstep(LOOKAHEAD_US - 150_000, LOOKAHEAD_US, distance))
		if scale > 0.05:
			var at := Vector2(x, 0)
			_disc(at, 10.5 * scale, Ink.ROSE, 2.4 * scale)
			draw_line(at + Vector2(-6, -2) * scale, at + Vector2(-3, -6) * scale,
					PAPER, 2.7 * scale, true)
	# 长按时手指停在圈上。只有真正松手得分才抬指并绽放星光。
	var fingertip := 23.0 - 12.0 * maxf(tap, smoothstep(0, Ground.HOLD_US, _held_us))
	if won:
		var t := float(_song_us - _flash_us) / Ink.LIFE_US
		_sparkles(t)
		if _release_hit and _held_us < 0:
			fingertip = 23.0 + 7.0 * sin(PI * t)
	_hand(center + Vector2(2, fingertip))


func _draw_hold() -> void:
	var progress := minf(1.0, float(_held_us) / Ground.HOLD_US)
	var ready := _release_target_us >= 0
	if not ready and progress >= 1.0:
		return
	# 短按时只留下很淡的起笔，避免连续轻点时反复闪出完整圆环。
	if progress > 0.04:
		var alpha := smoothstep(0.04, 0.55, progress)
		var end := -PI * 0.5 + TAU * progress
		draw_arc(Vector2.ZERO, 23.0, -PI * 0.5, end, 40, Color(OUTLINE, alpha), 5.5, true)
		draw_arc(Vector2.ZERO, 23.0, -PI * 0.5, end, 40, Color(Ink.ROSE, alpha), 3.0, true)
	# 整条连带贯穿所有可松开的拍点，不会在跨拍时断开，也不会延伸到尾拍之后。
	var remaining := mini(LOOKAHEAD_US, _beats[-1] - _song_us)
	var length := remaining * RADIUS / Judge.WINDOW_US * smoothstep(0.55, 1.0, progress)
	if length > 24.0:
		draw_line(Vector2(24, 0), Vector2(length, 0), Color("f8adc3"), 7.0, true)
		draw_line(Vector2(24, -1), Vector2(length, -1), Color("ffe3ea"), 1.8, true)
	if ready:
		draw_line(Vector2(31, 35), Vector2(94, 34), Color("f8adc3"), 4.5, true)
		draw_string(get_theme_default_font(), Vector2(32, 34), "踩拍松开",
				HORIZONTAL_ALIGNMENT_LEFT, -1, 15, OUTLINE)


func _disc(at: Vector2, radius: float, color: Color, stroke: float) -> void:
	var edge := PackedVector2Array()
	for i in 13:
		var angle := TAU * i / 13.0
		var r := radius * (1.0 + 0.026 * sin(4.0 * angle + 0.2))
		edge.append(at + Vector2.from_angle(angle) * r)
	draw_colored_polygon(edge, color)
	edge.append(edge[0])
	draw_polyline(edge, OUTLINE, stroke, true)


func _sparkles(t: float) -> void:
	var spread := 1.0 - (1.0 - t) * (1.0 - t)
	var radius := 8.0 * (1.0 - smoothstep(0.5, 1.0, t))
	if radius < 0.3:
		return
	for d in [Vector2(-0.87, -0.55), Vector2(0.55, -0.89), Vector2(-1.02, 0.39)]:
		var at: Vector2 = d * (22 + spread * 15)
		var shape := PackedVector2Array()
		for i in 8:
			shape.append(at + Vector2.from_angle(i * PI / 4.0 + 0.23) * radius * (1 if i % 2 == 0 else 0.37))
		draw_colored_polygon(shape, Ink.GOLD if d.y < 0 else Ink.ROSE)
		shape.append(shape[0])
		draw_polyline(shape, OUTLINE, radius * 0.21, true)
		radius *= 0.79


func _hand(tip: Vector2) -> void:
	draw_set_transform(tip, -0.22)
	var hand := PackedVector2Array([
		Vector2(-3, 14), Vector2(-3.5, 3), Vector2(-2, 0.5), Vector2(1, 0),
		Vector2(3, 2), Vector2(3.4, 9), Vector2(7, 8.8), Vector2(9, 10.5),
		Vector2(12, 10.3), Vector2(14, 12.5), Vector2(16, 13), Vector2(17, 16.5),
		Vector2(15, 24), Vector2(12, 27), Vector2(0, 27), Vector2(-9, 18),
		Vector2(-10, 15), Vector2(-8, 13), Vector2(-6, 13), Vector2(-3, 15.4),
	])
	draw_colored_polygon(hand, PAPER)
	draw_polyline(hand, OUTLINE, 2.4, true)
	draw_line(Vector2(3.3, 8.5), Vector2(3.5, 13), OUTLINE, 1.8, true)
	draw_line(Vector2(9, 10), Vector2(8.8, 14.5), OUTLINE, 1.8, true)
	var cuff := PackedVector2Array([Vector2(-2, 26), Vector2(15, 25), Vector2(15.4, 31),
			Vector2(-1, 32), Vector2(-2, 26)])
	draw_colored_polygon(cuff, Ink.MINT)
	draw_polyline(cuff, OUTLINE, 2.4, true)
