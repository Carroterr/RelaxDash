extends Node2D

const Xiaopai := preload("res://demo/xiaopai.gd")
const RunActor := preload("res://demo/skating/run_actor.gd")
const NORMAL := preload("res://assets/ui/panels/song_normal.png")
const SELECTED := preload("res://assets/ui/panels/song_selected.png")
const TITLES := ["欢跳步", "代步车", "双排轮滑", "跳跳杆", "气球"]
const STYLES := ["骨骼动画", "显示关节", "帧动画"]
const INK := Color("292225")

var _guides := preload("res://demo/skating/skate_guides.gd").new()
var _style := 2
var _shown_mode := -1
var session := preload("res://demo/skating/play_session.gd").new()
var _origin_us := 0
var _distance := 0.0
@onready var player: Xiaopai = $Player
@onready var modes: HFlowContainer = $Modes
@onready var _actor := RunActor.new(session, player)


func _ready() -> void:
	_origin_us = Time.get_ticks_usec()
	session.reset(Xiaopai.Mode.SKATES, PackedInt64Array(), 0)
	session.preview_rides = true
	# 牵绳时画幅比地面动作高，在放大预览中为最上方的气球留出空间。
	$Player/Balloon.scale = Vector2.ONE * 0.70
	player.force_mode(session.mode)
	_actor.present(0.0)
	add_child(_guides)
	_guides.z_index = 24
	for index in STYLES.size():
		var button := Button.new()
		button.text = STYLES[index]
		button.custom_minimum_size = Vector2(100, 38)
		button.add_theme_font_size_override("font_size", 14)
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(_set_style.bind(index))
		$Renderers.add_child(button)
	_set_style(_style)
	for index in TITLES.size():
		var button := Button.new()
		button.text = "%d  %s" % [index + 1, TITLES[index]]
		button.custom_minimum_size = Vector2(96, 54)
		button.add_theme_font_size_override("font_size", 14)
		button.focus_mode = Control.FOCUS_NONE
		for state in ["font_color", "font_hover_color", "font_pressed_color"]:
			button.add_theme_color_override(state, INK)
		button.pressed.connect(_select_mode.bind(index))
		modes.add_child(button)
	_highlight_mode()


func _set_style(index: int) -> void:
	_style = index
	player.use_skeleton = index != 2
	_guides.visible = index == 1
	for i in STYLES.size():
		var button: Button = $Renderers.get_child(i)
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color("ffcf65") if i == index else Color("fff6e2")
		bg.set_corner_radius_all(11)
		bg.set_border_width_all(2)
		bg.border_color = INK
		for state in ["normal", "hover", "pressed"]:
			button.add_theme_stylebox_override(state, bg)
		for color in ["font_color", "font_hover_color", "font_pressed_color"]:
			button.add_theme_color_override(color, INK)
	if session.mode == Xiaopai.Mode.SKATES and not player.changing():
		player.show_skates(session.view())
		_guides.rig = player.get_node("SkatePose").rig
	_guides.queue_redraw()


func _highlight_mode() -> void:
	_shown_mode = session.mode
	$Renderers.visible = session.mode == Xiaopai.Mode.SKATES
	$Hint.text = "按住加速　上划起跳　空中点按或下划" if session.mode == Xiaopai.Mode.SKATES \
			else "连点抬膝、挥手、跃步　上划转圈跳"
	if session.mode == Xiaopai.Mode.POGO:
		$Hint.text = "轻点转一圈　连点续转　停手落地"
	elif session.mode == Xiaopai.Mode.SCOOTER:
		$Hint.text = "逐拍点头　上划转圈跳"
	elif session.mode == Xiaopai.Mode.BALLOON:
		$Hint.text = "离车后连点交替踢腿　上划轻轻上浮"
	for index in modes.get_child_count():
		var button: Button = modes.get_child(index)
		var style := StyleBoxTexture.new()
		style.texture = SELECTED if index == session.mode else NORMAL
		for state in ["normal", "hover", "pressed"]:
			button.add_theme_stylebox_override(state, style)


func _select_mode(index: int) -> void:
	if session.mode == index and not session.airborne:
		return
	session.advance_to(Time.get_ticks_usec() - _origin_us)
	session.set_mode(index)
	_actor.change(index)


func _input(event: InputEvent) -> void:
	if _actor.captured(event):
		_dispatch(event)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode >= KEY_1 and event.keycode <= KEY_5:
			_select_mode(event.keycode - KEY_1)
		elif event.keycode == KEY_B and $Renderers.visible:
			_set_style(2 if player.use_skeleton else 0)
		elif event.keycode == KEY_V and $Renderers.visible:
			_set_style(0 if _style == 1 else 1)
	elif (event is InputEventMouseButton or event is InputEventScreenTouch) and event.pressed:
		_dispatch(event)


func _dispatch(event: InputEvent) -> void:
	var ticks := Time.get_ticks_usec()
	if _actor.input(event, ticks - _origin_us, 0, ticks):
		get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	session.advance_to(Time.get_ticks_usec() - _origin_us)
	if _shown_mode != session.mode:
		_highlight_mode()
	_actor.present(delta)
	if _guides.visible:
		_guides.rig = player.get_node("SkatePose").rig
		_guides.queue_redraw()
	_distance = fposmod(session.distance, 72.0)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(0, 426, 360, 214), INK)
	for x in range(0, 432, 72):
		draw_line(Vector2(x - _distance, 445), Vector2(x - _distance + 25, 445), Color("f7dea1"), 3.0)
