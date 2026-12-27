extends RefCounted

## 欢跳步、代步车和跳跳杆共用的跟步间隔。所有走法的起跳由划动决定。
const MIN_STEP_US := 100_000

var interval := INF
var _last_step_us := -1
var _was_touch := false


func reset() -> void:
	_last_step_us = -1
	interval = INF


## 只决定是否开始新一步。密点不推迟下一次落步，也不影响判拍和划动。
func read_accepted(event: InputEvent, now_us: int) -> bool:
	var elapsed := now_us - _last_step_us
	if _last_step_us >= 0 and elapsed < MIN_STEP_US:
		return false
	var touch := event is InputEventScreenTouch
	interval = elapsed / 1_000_000.0 if _last_step_us >= 0 and _was_touch == touch else INF
	_last_step_us = now_us
	_was_touch = touch
	return true
