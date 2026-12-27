extends Control

signal opened
signal closed
signal qte_changed(enabled: bool)

const INK := Color("262125")
const CREAM := Color("fff3dd")
const PINK := Color("ee85aa")
const YELLOW := Color("f5ce78")
const SHADOW := Color("422a4638")
const FOCUS := preload("res://assets/ui/icons/focus_small.png")

@onready var _gear: Button = %SettingsButton
@onready var _toggle: Button = %QteToggle
@onready var _close: Button = %CloseSettings
@onready var _modal: ColorRect = $Modal
@onready var _paper: Control = $Modal/Paper


func _ready() -> void:
	_gear.pressed.connect(open_panel)
	_close.pressed.connect(close_panel)
	_toggle.toggled.connect(qte_changed.emit)
	_modal.gui_input.connect(_on_backdrop_input)
	_gear.draw.connect(_draw_sticker.bind(_gear))
	_close.draw.connect(_draw_sticker.bind(_close))
	_paper.draw.connect(_draw_paper)
	_toggle.draw.connect(_draw_toggle)


func set_qte_enabled(enabled: bool) -> void:
	%QteToggle.set_pressed_no_signal(enabled)


func is_open() -> bool:
	return _modal.visible


func open_panel() -> void:
	if is_open():
		return
	_modal.show()
	_toggle.grab_focus()
	opened.emit()


func close_panel() -> void:
	if not is_open():
		return
	_modal.hide()
	if _gear.is_visible_in_tree():
		_gear.grab_focus()
	closed.emit()


func _on_backdrop_input(event: InputEvent) -> void:
	# 等抬手再收起遮罩，避免同一次点击落到下面的暂停按钮上。
	if event is InputEventMouseButton:
		if event.button_index != MOUSE_BUTTON_LEFT:
			return
	elif not event is InputEventScreenTouch:
		return
	_modal.accept_event()
	if not event.pressed and not event.canceled and not _paper.get_rect().has_point(event.position):
		close_panel()


func _draw_sticker(button: Button) -> void:
	# 沿用暂停键的偏心轮廓、分段粗线和两像素焦点出血。
	var edge := PackedVector2Array([
		Vector2(-22, -6), Vector2(-17, -16), Vector2(-7, -21), Vector2(4, -23),
		Vector2(15, -19), Vector2(22, -11), Vector2(23, 2), Vector2(19, 14),
		Vector2(10, 21), Vector2(-2, 23), Vector2(-13, 20), Vector2(-21, 12), Vector2(-23, 2),
	])
	var center := button.size * 0.5
	var scale_factor := Vector2.ONE if button == _gear else Vector2(0.72, 0.72)
	var fill := PINK
	if button.is_pressed():
		fill = fill.darkened(0.12)
		center += Vector2(1, 2)
	elif button.is_hovered():
		fill = fill.lightened(0.18)
	if button.has_focus():
		var margin := 2.0 if button == _gear else -1.0
		button.draw_texture_rect(FOCUS, Rect2(Vector2.ZERO, button.size).grow(margin), false)
	button.draw_set_transform(center + Vector2(3, 4) * scale_factor, 0, scale_factor)
	button.draw_colored_polygon(edge, SHADOW)
	button.draw_set_transform(center, 0, scale_factor)
	button.draw_colored_polygon(edge, fill)
	button.draw_polyline(edge.slice(0, 7), INK, 3.6, true)
	button.draw_polyline(edge.slice(6), INK, 2.6, true)
	button.draw_line(edge[-1], edge[0] + Vector2(-0.5, 1.4), INK, 2.3, true)
	button.draw_line(Vector2(-15, -9), Vector2(-10, -15), Color("ffcad7"), 2.7, true)
	if button == _close:
		button.draw_line(Vector2(-9, -8), Vector2(9, 9), INK, 4.8, true)
		button.draw_line(Vector2(8, -10), Vector2(-8, 9), INK, 5.5, true)
	else:
		var teeth := PackedVector2Array()
		for index in 8:
			var angle := index * TAU / 8 + 0.09
			for point in [Vector2(9.5, -3.5), Vector2(13, -2.6), Vector2(13, 2.6), Vector2(9.5, 3.5)]:
				teeth.append(point.rotated(angle))
		_stroke(button, teeth, INK, 1.0)
		button.draw_circle(Vector2.ZERO, 5.1, CREAM, true, -1, true)


func _stroke(canvas: Control, path: PackedVector2Array, fill: Color, width: float) -> void:
	canvas.draw_colored_polygon(path, fill)
	path.append(path[0])
	canvas.draw_polyline(path, INK, width, true)


func _draw_paper() -> void:
	var sheet := PackedVector2Array([
		Vector2(2, 16), Vector2(5, 8), Vector2(14, 2), Vector2(102, 0), Vector2(272, 1),
		Vector2(282, 5), Vector2(287, 14), Vector2(288, 83), Vector2(286, 242),
		Vector2(281, 251), Vector2(270, 255), Vector2(174, 254), Vector2(15, 256),
		Vector2(5, 251), Vector2(0, 241), Vector2(1, 187),
	])
	_paper.draw_set_transform(Vector2(7, 10))
	_paper.draw_colored_polygon(sheet, Color("301d344d"))
	_paper.draw_set_transform(Vector2(4, 5))
	_stroke(_paper, sheet.duplicate(), PINK, 2.6)
	_paper.draw_set_transform(Vector2.ZERO)
	_stroke(_paper, sheet, Color("fff6e5"), 3.1)
	# 斜贴的条纹纸胶带，两端留下参差的撕口。
	_paper.draw_set_transform(Vector2(34, 5), -0.24)
	_paper.draw_colored_polygon(PackedVector2Array([
		Vector2(-32, -10), Vector2(33, -9), Vector2(30, -5), Vector2(33, -2),
		Vector2(30, 3), Vector2(32, 9), Vector2(-32, 10), Vector2(-30, 5),
		Vector2(-33, 1), Vector2(-30, -3),
	]), Color("ffd777f2"))
	for x in range(-26, 24, 10):
		_paper.draw_line(Vector2(x, 9), Vector2(x + 6, -9), Color("fff5db99"), 3, true)
	_paper.draw_set_transform(Vector2(144, 35))
	_paper.draw_line(Vector2(-32, 10), Vector2(33, 7), YELLOW, 8, true)
	for side in [-1, 1]:
		_paper.draw_line(Vector2(side * 35, -6), Vector2(side * 42, -12), INK, 2.4, true)
		_paper.draw_line(Vector2(side * 37, 0), Vector2(side * 47, -2), INK, 2, true)
		_paper.draw_dashed_line(
			Vector2(side * 60, 121), Vector2(side * 112, 120), Color("b58d80"), 1.5, 5
		)
	_draw_tap()


func _draw_tap() -> void:
	_paper.draw_set_transform(Vector2(139, 149))
	_paper.draw_circle(Vector2.ZERO, 13, PINK, true, -1, true)
	_paper.draw_circle(Vector2.ZERO, 13, INK, false, 2.4, true)
	_paper.draw_circle(Vector2.ZERO, 8, CREAM, false, 2.2, true)
	for angle in [-2.85, -2.32, -1.8]:
		var ray := Vector2.from_angle(angle)
		_paper.draw_line(ray * 16.5, ray * 23, INK, 2.2, true)
	# 指尖压在两圈中心。露出的拇指和袖口区分手势与鼠标箭头。
	_paper.draw_set_transform(Vector2(139, 149), -0.56)
	_stroke(_paper, PackedVector2Array([
		Vector2(-3, 15), Vector2(-3, 0), Vector2(-1, -2), Vector2(2, -2),
		Vector2(3, 0), Vector2(3, 9), Vector2(6, 8), Vector2(9, 10),
		Vector2(12, 10), Vector2(14, 13), Vector2(17, 14), Vector2(17, 20),
		Vector2(13, 29), Vector2(-1, 29), Vector2(-11, 17), Vector2(-11, 14),
		Vector2(-8, 12), Vector2(-3, 16),
	]), Color("fffcf4"), 2.1)
	_stroke(_paper, PackedVector2Array([
		Vector2(-2, 26), Vector2(14, 27), Vector2(14, 33), Vector2(-2, 32),
	]), YELLOW, 2)
	_paper.draw_set_transform(Vector2(102, 159), 0.2)
	_stroke(_paper, PackedVector2Array([
		Vector2(0, -9), Vector2(2, -2), Vector2(7, 0), Vector2(2, 2),
		Vector2(0, 8), Vector2(-2, 2), Vector2(-7, 0), Vector2(-2, -2),
	]), YELLOW, 1.6)
	_paper.draw_set_transform(Vector2(181, 152), 0.21)
	_paper.draw_circle(Vector2(-3, 4), 3.6, INK, true, -1, true)
	var stem := PackedVector2Array([Vector2(0, 4), Vector2(0, -9), Vector2(7, -6)])
	_paper.draw_polyline(stem, INK, 2.6, true)


func _draw_toggle() -> void:
	var enabled := _toggle.button_pressed
	var fill := Color("ffdee5") if enabled else Color("f2e5d8")
	var down := _toggle.get_draw_mode() == BaseButton.DRAW_PRESSED and not enabled
	if _toggle.is_hovered():
		fill = fill.darkened(0.045)
	_toggle.draw_set_transform(Vector2(0, 1 if down else 0))
	var row := Rect2(Vector2(12, 0), Vector2(228, 56))
	_toggle.draw_rect(row, fill, true, -1, true)
	_toggle.draw_rect(Rect2(0, 12, 252, 32), fill, true, -1, true)
	for x in [12, 240]:
		for y in [12, 44]:
			_toggle.draw_circle(Vector2(x, y), 12, fill, true, -1, true)
	if _toggle.has_focus():
		_toggle.draw_arc(Vector2(17, 27), 21, 2.47, 3.69, 9, INK, 2.2, true)
		_toggle.draw_arc(Vector2(235, 29), 21, -0.67, 0.55, 9, INK, 2.2, true)
	var track := PINK if enabled else Color("c5babc")
	for radius in [17.5, 15.0]:
		var color := INK if radius > 16 else track
		_toggle.draw_rect(Rect2(179, 28 - radius, 40, radius * 2), color, true, -1, true)
		for x in [179, 219]:
			_toggle.draw_circle(Vector2(x, 28), radius, color, true, -1, true)
	var knob := Vector2(218 if enabled else 180, 28)
	_toggle.draw_circle(knob, 12.7, INK, true, -1, true)
	_toggle.draw_circle(knob, 10.5, CREAM, true, -1, true)
	var font := _toggle.get_theme_default_font()
	var baseline := 28 + roundf((font.get_ascent(16) - font.get_descent(16)) * 0.5)
	_toggle.draw_string(
		font, Vector2(169 if enabled else 201, baseline), "开" if enabled else "关",
		HORIZONTAL_ALIGNMENT_CENTER, 28, 16, INK
	)
