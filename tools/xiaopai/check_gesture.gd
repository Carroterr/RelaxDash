extends SceneTree

## Godot --headless --script res://tools/xiaopai/check_gesture.gd
const Gesture := preload("res://demo/skating/play_gesture.gd")
const StepInput := preload("res://demo/step_input.gd")
const ORIGIN := Vector2(180, 480)

var gesture := Gesture.new()
var checks := 0
var failures := 0
var touch := false
var context := "ground"


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		push_error("%s %s %s" % ["touch" if touch else "mouse", context, label])
		failures += 1


func _button(down: bool, index := 3, cancel := false) -> InputEvent:
	var event: InputEvent
	if touch:
		var tap := InputEventScreenTouch.new()
		tap.index = index
		event = tap
	else:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_LEFT
		event = mouse
	event.position = ORIGIN
	event.pressed = down
	event.canceled = cancel
	return event


func _motion(x: float, y: float, index := 3) -> InputEvent:
	var event: InputEvent
	if touch:
		var drag := InputEventScreenDrag.new()
		drag.index = index
		event = drag
	else:
		var mouse := InputEventMouseMotion.new()
		mouse.button_mask = MOUSE_BUTTON_MASK_LEFT
		event = mouse
	event.position = ORIGIN + Vector2(x, y)
	return event


func _release(offset: Vector2, canceled := false) -> InputEvent:
	var event := _button(false, 3, canceled)
	event.position = ORIGIN + offset
	return event


func _expect(event: InputEvent, us: int, expected: String) -> void:
	var actual := gesture.read(event, us, context)
	_check(actual == expected, "%s @%d 期望 [%s] 收到 [%s]" % [
		event.get_class(), us, expected, actual,
	])


func _taps() -> void:
	# E1 与 E6。只交付每个真正按下和抬指。交叉与特技资格另由运动模块判断。
	for ms in [0, 180, 360, 720, 1081]:
		_expect(_button(true), ms * 1000, "press")
		_expect(_button(true), ms * 1000 + 1, "")
		_expect(_button(false), ms * 1000 + 40_000, "release")
	context = "air"
	for ms in [140, 240, 400, 540, 780]:
		_expect(_button(true), ms * 1000, "press")
		_expect(_motion(0, -5), ms * 1000 + 1, "")
		if ms == 780:
			gesture.consume()
			context = "ground"
		_expect(_button(false), ms * 1000 + 40_000, "end" if ms == 780 else "release")


func _ground_swipes() -> void:
	# 轮滑与其他三种走法共用方向和距离阈值。
	_expect(_button(true), 0, "press")
	_expect(_motion(0, 16), 10_000, "")
	_expect(_motion(16, 0), 15_000, "")
	_expect(_motion(0, -15.99), 20_000, "")
	_expect(_motion(0, -16), 260_000, "up")
	_check(gesture.active, "越线后仍保留指针")
	var ground := context
	context = "air" if ground == "ground" else "legacy_air"
	_expect(_motion(0, 40), 270_000, "")
	_expect(_button(true), 290_000, "")
	_expect(_release(Vector2(0, 40)), 300_000, "end")
	context = ground
	_expect(_button(true), 0, "press")
	_expect(_motion(16.125, -20), 40_000, "")
	_expect(_motion(-16, -20), 40_001, "up")
	_expect(_button(false), 60_000, "end")
	for offset in [Vector2(0, -15.99), Vector2(0, 16), Vector2(16, 0), Vector2(16.125, -20)]:
		_expect(_button(true), 0, "press")
		_expect(_release(offset), 30_000, "release")
	_expect(_button(true), 0, "press")
	_expect(_release(Vector2(0, -16), true), 40_000, "cancel")
	_expect(_button(true), 50_000, "press")
	_expect(_release(Vector2(0, -16)), 60_000, "up")
	_check(not gesture.active, "松开越线后指针立即可用")
	_expect(_motion(0, -40), 61_000, "")


func _air_swipes() -> void:
	context = "air"
	for us in [99_999, 100_000, 100_001, 101_000]:
		_expect(_button(true), 1_000_000, "press")
		_expect(_motion(0, 15.99), 1_020_000, "")
		_expect(_motion(-16, 20), 1_000_000 + us, "down" if us <= 100_000 else "")
		_expect(_motion(0, 80), 1_000_000 + us, "")
		_expect(_button(false), 2_000_000, "end" if us <= 100_000 else "release")
		_expect(_button(true), 3_000_000, "press")
		_expect(_release(Vector2(0, 16)), 3_000_000 + us, "down" if us <= 100_000 else "release")
		_check(not gesture.active, "松开下划后指针立即可用")

	# 误划后同一指反向越线不能重新选招。刚好按满 100 毫秒仍可识别误划。
	for offset in [Vector2(16, 0), Vector2(-16, 0), Vector2(0, -16), Vector2(16.125, 20)]:
		_expect(_button(true), 0, "press")
		_expect(_motion(offset.x, offset.y), 40_000, "reject")
		_check(gesture.active, "误划后等待原指抬起")
		_expect(_motion(0, 16), 50_000, "")
		_expect(_release(Vector2(0, 40)), 60_000, "end")
		_expect(_button(true), 0, "press")
		_expect(_release(offset), 100_000, "reject")
		_check(not gesture.active, "在抬指时识别误划")
		_expect(_button(true), 0, "press")
		_expect(_release(offset), 100_001, "release")
	_expect(_button(true), 0, "press")
	_expect(_motion(-15.99, -1), 10_000, "")
	_expect(_release(Vector2(1, -15.99)), 40_000, "release")
	_expect(_button(true), 0, "press")
	_expect(_release(Vector2(0, 16), true), 100_000, "cancel")
	_check(not gesture.active, "100 毫秒取消优先于越线")


func _exclusion() -> void:
	# E8。触摸编号无需从 0 开始，其他设备与附加触点不得接管或取消。
	var simulated := _button(true)
	simulated.device = InputEvent.DEVICE_ID_EMULATION
	_expect(simulated, 0, "")
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = true
	_expect(right, 0, "")
	_expect(_motion(0, -40), 0, "")
	_expect(_button(true), 1, "press")
	var other := _motion(0, -40)
	other.device = 1
	_expect(other, 2, "")
	if touch:
		_expect(_button(true, 4), 3, "")
		_expect(_motion(0, -40, 4), 4, "")
		_expect(_button(false, 4, true), 5, "")
		_expect(_button(false, 4), 6, "")
	touch = not touch
	_expect(_button(true), 7, "")
	_expect(_motion(0, -40), 8, "")
	_expect(_button(false), 9, "")
	touch = not touch
	_check(gesture.active, "未被其他指针打断")
	_expect(_button(false, 3, true), 10, "cancel")
	_check(not gesture.active and gesture.pointer == (3 if touch else -1), "取消后保留指针编号")
	_check(gesture.source == ("touch" if touch else "mouse"), "取消后保留来源")
	_expect(_button(false), 11, "")
	_expect(_button(true), 12, "press")
	gesture.reset()
	_expect(_button(false), 13, "")


func _legacy() -> void:
	context = "legacy"
	var taps := StepInput.new()
	for us in [0, 100_000, 200_000]:
		var press := _button(true)
		_expect(press, us, "press")
		taps.read_accepted(press, us)
		_check(taps.interval == (INF if us == 0 else 0.1), "快速连点仍保留跟步间隔")
		_expect(_button(false), us + 40_000, "release")
	taps.reset()
	_check(taps.interval == INF, "重置清除步时")
	context = "legacy_air"
	_expect(_button(true), 0, "press")
	_expect(_motion(16, 0), 10_000, "")
	_expect(_motion(0, -16), 20_000, "")
	_expect(_motion(0, 16), 30_000, "")
	_expect(_release(Vector2(0, -16)), 40_000, "release")
	_expect(_button(true), 100_000, "press")
	context = "legacy"
	gesture.consume()
	_expect(_release(Vector2(0, -16)), 110_000, "end")


func _initialize() -> void:
	for device in [false, true]:
		touch = device
		context = "ground"
		_taps()
		_exclusion()
		for state in ["ground", "legacy"]:
			context = state
			_ground_swipes()
		_air_swipes()
		_legacy()
	print("GESTURE_CHECKS=", checks, " FAILURES=", failures)
	quit(1 if failures else 0)
