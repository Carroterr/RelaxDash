extends Control

## 制作用动作册。分类、可切换的变体和帧长都来自 Player 上的正式 SpriteFrames。
const INK := Color("292225")
const PAPER := Color("faf0dc")
const MINT := Color("8af2be")
const ROSE := Color("fb88a5")
const GOLD := Color("ffdc70")
const MUTED := Color("79625b")
const NAMES := {
	"g.auto": "自主滑行", "g.push": "蹬滑", "g.cross": "交叉步", "g.crouch": "压低加速",
	"g.sweep": "展臂侧滑", "g.flourish": "点轮亮相",
	"g.coast": "余速滑行", "g.save": "触地扶稳", "a.straight": "直跳", "a.cross": "交叉跳",
	"a.high": "高跳", "a.spin": "转身", "a.scissors": "剪刀换脚", "a.kick": "追加踢腿",
	"a.dive": "主动落地", "a.save": "空中扶稳", "g.normal": "普通落地", "g.arc": "单脚弧滑",
	"g.boost": "蹬出加速", "g.spring": "并轮压弹", "g.low": "低姿滑出",
}
const OPTIONS := {
	"beat": ["拍外", "踩拍"], "foot": ["左脚 0", "右脚 1"],
	"result": ["成功", "失败"], "arms": ["原动作", "轻摆臂", "强摆臂"],
}

@onready var player: AnimatedSprite2D = $Player
@onready var frames := player.sprite_frames
var _groups := {"地面": [], "起跳": [], "特技": [], "落地": [], "失衡": []}
var _clips := {}
var _section := "特技"
var _action := "a.scissors"
var _choice := {"beat": 1, "foot": 0, "result": 0, "arms": 0}
var _ends := PackedInt64Array()
var _time_us := 0.0
var _playing := true
var _slow := true
var _track := Rect2()
var _scrubbing := false
var _touch := -1
var _pressed: Button
var _extra := 0.0
var _art_bounds := Rect2()


func _ready() -> void:
	# 独立运行的竖屏加高时，留出更多空间检查画面，不改项目的拉伸设置。
	get_window().content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	for key in frames.get_animation_names():
		_register(key)
		# 裁边后的图块以脚底为原点合并。只在打开动作册时计算一次全册范围。
		for i in frames.get_frame_count(key):
			var tile := frames.get_frame_texture(key, i) as AtlasTexture
			_art_bounds = _art_bounds.merge(Rect2(player.offset + tile.margin.position, tile.region.size))
	var order := NAMES.keys()
	for section in _groups:
		_groups[section].sort_custom(func(a, b):
			return order.find(a.replace("g.wobble.", "a.")) < order.find(b.replace("g.wobble.", "a.")))
		_add($Sections, section, section, _select_section.bind(section))
	_add($Transport, "Previous", "上一帧", _step.bind(-1))
	_add($Transport, "Play", "", _toggle_play)
	_add($Transport, "Next", "下一帧", _step.bind(1))
	_add($Transport, "Speed", "", _toggle_speed)
	resized.connect(_layout)
	_select_action(_action)


func _register(key: String) -> void:
	var parts := Array(key.split("."))
	var clip := {"key": key}
	var arms := ["", "w", "h"].find(parts[0])
	if arms > 0:
		parts.pop_front()
	var failed: bool = parts[1] == "fail"
	if failed:
		parts.remove_at(1)
	if parts.back() in ["hit", "free"]:
		clip.beat = int(parts.pop_back() == "hit")
	if parts.back() in ["0", "1"]:
		clip.foot = int(parts.pop_back())
	var action := ".".join(parts)
	# 连拍派生只有命中画稿。从拍外动作切入时也始终可以预览和换脚。
	if action in ["g.sweep", "g.flourish"]:
		clip.erase("beat")
	var group := "地面"
	if parts[0] == "a":
		group = "起跳" if parts[1] in ["straight", "high", "cross"] else "特技"
		if group == "特技":
			if parts[1] != "save":
				clip.result = int(failed)
			if not failed:
				clip.arms = maxi(0, arms)
	elif parts[1] == "wobble":
		group = "失衡"
	elif parts[1] in ["normal", "arc", "boost", "spring", "low"]:
		group = "落地"
	if not _clips.has(action):
		_clips[action] = []
		_groups[group].append(action)
	_clips[action].append(clip)


func _select_section(section: String) -> void:
	if section != _section:
		_section = section
		_select_action(_groups[section][0])


func _select_action(action: String) -> void:
	_action = action
	_time_us = 0
	for button in $Sections.get_children():
		_style(button, INK if button.text == _section else PAPER, false)
	_clear($Actions)
	$Actions.columns = ceili(_groups[_section].size() / 2.0)
	for id in _groups[_section]:
		var title: String = NAMES.get(id.replace("g.wobble.", "a."), id)
		var button := _add($Actions, id.replace(".", "_"), title, _select_action.bind(id))
		_style(button, GOLD if id == action else Color("fff9ec"), true)
	_show_variant()


func _cycle(option: String) -> void:
	_choice[option] = (_choice[option] + 1) % OPTIONS[option].size()
	_show_variant()


func _show_variant() -> void:
	# 不可用的维度沿用上一次选择。剪刀换脚切到失败再返回时，仍是原脚、原摆臂。
	var selected: Dictionary
	var available := {}
	for clip in _clips[_action]:
		var matches := true
		for option in OPTIONS:
			if clip.has(option):
				available[option] = true
				if clip[option] != _choice[option]:
					matches = false
		if matches:
			selected = clip
	_clear($Variants)
	for option in OPTIONS:
		if not available.has(option):
			continue
		var label: String = OPTIONS[option][_choice[option]]
		var button := _add($Variants, option, label, _cycle.bind(option))
		button.disabled = not selected.has(option)
		if button.disabled:
			button.text = "不分脚" if option == "foot" else "无摆臂"
		var accent: bool = (option == "beat" and _choice.beat) or (option == "result" and _choice.result)
		_style(button, ROSE if accent else MINT, true)
	player.animation = selected.key
	_ends.clear()
	var elapsed := 0
	var unit := 1_000_000.0 / frames.get_animation_speed(selected.key)
	for i in frames.get_frame_count(selected.key):
		elapsed += roundi(frames.get_frame_duration(selected.key, i) * unit)
		_ends.append(elapsed)
	_set_time(minf(_time_us, elapsed - 1))
	_layout()


func _set_time(us: float) -> void:
	_time_us = us
	var frame := _ends.bsearch(int(us), false)
	if frame != player.frame:
		player.frame = frame
		queue_redraw()


func _process(delta: float) -> void:
	if _playing:
		_set_time(fmod(_time_us + delta * (250_000 if _slow else 1_000_000), _ends[-1]))


func _step(direction: int) -> void:
	_seek(posmod(player.frame + direction, _ends.size()))


func _seek(index: int) -> void:
	if _playing:
		_toggle_play()
	_set_time(_ends[index - 1] if index > 0 else 0)


func _toggle_play() -> void:
	_playing = not _playing
	_update_transport()


func _toggle_speed() -> void:
	_slow = not _slow
	_update_transport()


func _update_transport() -> void:
	$Transport/Play.text = "暂停" if _playing else "播放"
	$Transport/Speed.text = "慢放 ¼" if _slow else "原速"
	_style($Transport/Play, ROSE, true)
	_style($Transport/Speed, MINT if _slow else PAPER, true)


func _clear(row: Container) -> void:
	for button in row.get_children():
		row.remove_child(button)
		button.queue_free()


func _add(row: Container, id: String, title: String, callback: Callable) -> Button:
	var button := Button.new()
	button.name = id
	button.text = title
	button.focus_mode = Control.FOCUS_NONE
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 15)
	button.pressed.connect(callback)
	_style(button, Color("fff9ec"), true)
	row.add_child(button)
	return button


func _style(button: Button, fill: Color, outline: bool) -> void:
	var box := StyleBoxFlat.new()
	box.set_corner_radius_all(10)
	box.bg_color = fill
	box.border_color = INK
	box.set_border_width_all(2 if outline else 0)
	button.add_theme_stylebox_override("normal", box)
	button.add_theme_stylebox_override("disabled", StyleBoxEmpty.new())
	button.add_theme_color_override("font_disabled_color", Color("a28a7f"))
	button.add_theme_color_override("font_color", PAPER if fill == INK else INK)
	for state in ["hover", "pressed"]:
		var over := box.duplicate() as StyleBoxFlat
		over.bg_color = fill.lerp(GOLD if fill != GOLD else ROSE, 0.55 if state == "hover" else 1.0)
		button.add_theme_stylebox_override(state, over)
		button.add_theme_color_override("font_" + state + "_color", INK)


func _layout() -> void:
	var width := size.x - 32
	_extra = maxf(0.0, size.y - 640.0)
	var ground := roundf(size.y - 222.0 - _extra * 0.34)
	$Sections.position = Vector2(16, 47 + _extra * 0.06)
	$Sections.size = Vector2(width, 33 + _extra * 0.05)
	$Actions.position = Vector2(16, 88 + _extra * 0.14)
	$Actions.size = Vector2(width, 72 + _extra * 0.14)
	$Variants.position = Vector2(16, ground + 32 + _extra * 0.08)
	$Variants.size = Vector2(width, 38 + _extra * 0.06)
	$Transport.position = Vector2(16, size.y - 90 - _extra * 0.08)
	$Transport.size = Vector2(width, 44 + _extra * 0.05)
	_track = Rect2(102, size.y - 146 - _extra * 0.13, width - 150, 47)
	# 所有序列使用同一缩放和足底锚点，切换动作时画面不会跟着裁边跳动。
	var half_width := maxf(-_art_bounds.position.x, _art_bounds.end.x) + 1.0
	var room_above: float = ground - $Actions.get_rect().end.y - 11.0
	player.scale = Vector2.ONE * minf(width / (2.0 * half_width), room_above / -_art_bounds.position.y)
	player.position = Vector2(size.x / 2, ground)
	_update_transport()
	queue_redraw()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_LEFT, KEY_RIGHT:
				_step(1 if event.keycode == KEY_RIGHT else -1)
			KEY_UP, KEY_DOWN:
				var actions: Array = _groups[_section]
				var index := actions.find(_action) + (1 if event.keycode == KEY_DOWN else -1)
				_select_action(actions[posmod(index, actions.size())])
			KEY_SPACE:
				if not event.echo:
					_toggle_play()
			_:
				return
	elif event is InputEventMouseButton or event is InputEventMouseMotion:
		if event.device != InputEvent.DEVICE_ID_EMULATION:
			if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
				_scrubbing = event.pressed and _track.has_point(event.position)
			if not _scrubbing:
				return
			_scrub(event.position.x)
	elif event is InputEventScreenTouch:
		if event.pressed and _touch == -1:
			_touch = event.index
			_scrubbing = _track.has_point(event.position)
			if _scrubbing:
				_scrub(event.position.x)
			else:
				for row in [$Sections, $Actions, $Variants, $Transport]:
					for button in row.get_children():
						if not button.disabled and button.get_global_rect().has_point(event.position):
							_pressed = button
		elif not event.pressed and event.index == _touch:
			_touch = -1
			_scrubbing = false
			if not event.canceled and is_instance_valid(_pressed) and _pressed.get_global_rect().has_point(event.position):
				_pressed.pressed.emit()
			_pressed = null
	elif event is InputEventScreenDrag and event.index == _touch and _scrubbing:
		_scrub(event.position.x)
	else:
		return
	get_viewport().set_input_as_handled()


func _scrub(x: float) -> void:
	var index := floori((x - _track.position.x) / _track.size.x * _ends.size())
	_seek(clampi(index, 0, _ends.size() - 1))


func _text(value: String, x: float, y: float, font_size: int, color := INK, right := false) -> void:
	var font := get_theme_default_font()
	if right:
		x -= font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	draw_string(font, Vector2(x, y), value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


func _draw() -> void:
	if _ends.is_empty():
		return
	draw_rect(Rect2(Vector2.ZERO, size), PAPER)
	draw_polyline(PackedVector2Array([Vector2(17, 32), Vector2(67, 30), Vector2(130, 31)]), GOLD, 10, true)
	_text("轮滑动作册", 17, 34, 23)
	draw_line(Vector2(142, 23), Vector2(148, 12), ROSE, 4, true)
	draw_line(Vector2(146, 28), Vector2(158, 25), ROSE, 4, true)
	_text("%d 条序列" % frames.get_animation_names().size(), size.x - 17, 31, 14, MUTED, true)
	var y := player.position.y
	draw_line(Vector2(18, y), Vector2(size.x - 18, y), INK, 2.5, true)
	draw_line(Vector2(36, y + 3), Vector2(99, y + 1), INK, 1.5, true)
	for x in [18, size.x / 2, size.x - 18]:
		draw_line(Vector2(x, y - 6), Vector2(x, y + 4), INK, 2, true)
	var tile := frames.get_frame_texture(player.animation, player.frame) as AtlasTexture
	_text(player.animation, 17, y + 22 + _extra * 0.04, 14)
	_text(tile.atlas.resource_path.get_file(), size.x - 17, y + 22 + _extra * 0.04, 14, MUTED, true)
	if not $Variants.get_child_count():
		_text("自主滑行   ·   双脚交替", 106, y + 58 + _extra * 0.11, 14, MUTED)
	var index := player.frame
	var center := _track.get_center().y
	var duration := _ends[index] - (_ends[index - 1] if index > 0 else 0)
	_text("%02d / %02d 帧" % [index + 1, _ends.size()], 17, center + 5, 15)
	_text("%d ms" % roundi(duration / 1000.0), size.x - 17, center + 5, 14, MUTED, true)
	var dx := _track.size.x / _ends.size()
	for i in _ends.size():
		var h := 22 if i == index else 12
		var ink := Color("d9416b") if i == index else Color("d2bda8")
		draw_rect(Rect2(_track.position.x + dx * i + 1, center - h / 2.0, dx - 2, h), ink)
	_text("↑↓ 切换动作      ←→ 逐帧      空格 播放 / 暂停", 35, size.y - 18, 13, MUTED)
