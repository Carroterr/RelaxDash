extends RefCounted

## 只追踪游玩区首先按下的指针。场景负责排除按钮和菜单，坐标为视口逻辑像素。
const SWIPE_PIXELS := 16.0
const VERTICAL_RATIO := 1.25
const DIVE_WINDOW_US := 100_000

var active := false
var source := ""
var pointer := -1
## 和来源、指针一样，保留至下一次初按，供松手时区分长按与拖动。
var dragged := false
var _device := 0
var _origin := Vector2.ZERO
var _pressed_us := 0
var _context := ""


func reset() -> void:
	active = false
	_context = ""


## 起跳、下划、落地或换装后仍等待原指松开，不交给新状态再次识别。
func consume() -> void:
	_context = ""


func read(event: InputEvent, now_us: int, context: String) -> String:
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return ""
	var touch := event is InputEventScreenTouch or event is InputEventScreenDrag
	if event is InputEventMouseButton:
		if event.button_index != MOUSE_BUTTON_LEFT:
			return ""
	elif not touch and not event is InputEventMouseMotion:
		return ""

	var input_source := "touch" if touch else "mouse"
	var index: int = event.index if touch else -1
	if active and (source != input_source or pointer != index or _device != event.device):
		return ""
	var button := event is InputEventScreenTouch or event is InputEventMouseButton
	if button:
		if event.canceled:
			if not active:
				return ""
			reset()
			return "cancel"
		if event.pressed:
			if active:
				return ""
			active = true
			source = input_source
			pointer = index
			dragged = false
			_device = event.device
			_origin = event.position
			_pressed_us = now_us
			_context = context
			return "press"
	if not active:
		return ""

	# 短划有时只收到按下和松开，最后一个坐标也要参与越线判断。
	var offset: Vector2 = event.position - _origin
	if maxf(absf(offset.x), absf(offset.y)) >= SWIPE_PIXELS:
		dragged = true
	var command := _swipe(offset, now_us) if _context == context else ""
	if button:
		if command.is_empty():
			command = "release" if _context == context else "end"
		reset()
	elif not command.is_empty():
		consume()
	return command


func _swipe(offset: Vector2, now_us: int) -> String:
	var horizontal := absf(offset.x)
	var vertical := absf(offset.y)
	var crossed := vertical >= SWIPE_PIXELS and vertical >= horizontal * VERTICAL_RATIO
	if _context == "ground" or _context == "legacy":
		return "up" if crossed and offset.y < 0 else ""
	if _context != "air" or now_us - _pressed_us > DIVE_WINDOW_US:
		return ""
	if crossed and offset.y > 0:
		return "down"
	# 空中明确划错方向时，取消未确认的点按。轻微抖动不改变点按意图。
	return "reject" if maxf(horizontal, vertical) >= SWIPE_PIXELS else ""
