extends Control

## 上部展开当前八秒，下方显示全曲概览。两个区域都可以拖动定位。
signal seek(seconds: float)

const Draft := preload("res://tools/beat_lab/draft.gd")
const INK := Color("202a35")
const SEA := Color("75dcbe")
const PAPER := Color("fff5de")
const ACCENT := Color("ff8d71")
const WIDTH := 968.0

var song: Draft
var seconds := 0.0
var _start := 0.0
var _span := 0.0
var _drag := false
var _overview := PackedFloat32Array()


func set_song(value: Draft) -> void:
	song = value
	seconds = 0.0
	_start = 0.0
	_drag = false
	if song != null:
		_span = minf(8.0, song.audio.get_length())
		_overview = _bars(0, song.audio.get_length())
	queue_redraw()


func move_to(time: float) -> void:
	seconds = clampf(time, 0.0, song.audio.get_length())
	if not _drag and (seconds < _start or seconds > _start + _span * 0.96):
		center()
	queue_redraw()


func center() -> void:
	_start = clampf(seconds - _span * 0.3, 0.0, song.audio.get_length() - _span)
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if song == null:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_drag = event.pressed
		if not _drag:
			center()
			return
	elif not (_drag and event is InputEventMouseMotion):
		return
	var fraction := clampf((event.position.x - 26.0) / WIDTH, 0.0, 1.0)
	if event.position.y >= 173:
		seek.emit(fraction * song.audio.get_length())
		center()
	else:
		seek.emit(_start + fraction * _span)


func _bars(start: float, span: float) -> PackedFloat32Array:
	var data := song.scan.envelope
	var bars := PackedFloat32Array()
	var index := roundi(start * 1000.0)
	for x in range(0, int(WIDTH), 3):
		var stop := mini(data.size(), roundi((start + span * (x + 3) / WIDTH) * 1000.0))
		var level := 0.0
		while index < stop:
			level = maxf(level, data[index])
			index += 1
		bars.append(minf(1.0, level))
	return bars


func _draw_bars(bars: PackedFloat32Array, y: float, height: float, color: Color) -> void:
	for i in bars.size():
		var half := maxf(1.0, height * bars[i])
		draw_rect(Rect2(26 + i * 3, y - half, 2, 2 * half), color)


func _draw() -> void:
	var frame := StyleBoxFlat.new()
	frame.set_corner_radius_all(14)
	frame.bg_color = INK
	draw_style_box(frame, Rect2(Vector2.ZERO, size))
	var font := get_theme_default_font()
	if song == null:
		draw_string(font, Vector2(0, 114), "打开或拖入 MP3、WAV 或 Ogg Vorbis 文件", HORIZONTAL_ALIGNMENT_CENTER, size.x, 21, PAPER)
		return
	_draw_bars(_bars(_start, _span), 92, 60, SEA)
	# 拍号与正式判定一致，从 0 开始。每逢主拍画一条细线，每四拍标一次拍号。
	for k in range(song.beats.bsearch(roundi(_start * 1e6)), song.beats.size()):
		var x := 26.0 + WIDTH * (song.beats[k] * 0.000001 - _start) / _span
		if x > WIDTH + 26.0:
			break
		draw_line(Vector2(x, 33), Vector2(x, 151), Color(PAPER, 0.58), 1.0)
		draw_circle(Vector2(x, 32), 2.8, PAPER)
		if k % 4 == 0 and x < WIDTH - 12:
			draw_string(font, Vector2(x - 4, 22), "#%d" % k, 0, -1, 13, PAPER)
	for i in range(ceili(_start), ceili(_start + _span)):
		var x := 26.0 + WIDTH * (i - _start) / _span
		if x < WIDTH - 12:
			draw_string(font, Vector2(x - 2, 167), "%ds" % i, 0, -1, 13, Color("a0b1c2"))
	var head := 26.0 + (seconds - _start) / _span * WIDTH
	draw_line(Vector2(head, 28), Vector2(head, 151), ACCENT, 2.5)
	draw_circle(Vector2(head, 30), 5, ACCENT)
	var scale := WIDTH / song.audio.get_length()
	_draw_bars(_overview, 194, 13, Color("566775"))
	draw_rect(Rect2(26 + _start * scale, 177, _span * scale, 34), Color(SEA, 0.34))
	var pos := 26.0 + seconds * scale
	draw_line(Vector2(pos, 176), Vector2(pos, 212), ACCENT, 3)
