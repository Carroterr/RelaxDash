extends RefCounted

## 一次轮滑起跳。物理和接招只读游玩时间，重音只供姿态使用。
const GRAVITY := 1000.0
const TAP_US := 100_000
const LAND_PREP_US := 100_000
const DIVE_US := 160_000
const REQUIRED_US := {"spin": 320_000, "scissors": 240_000, "kick": 180_000}
const READY_US := {"spin": 220_000, "scissors": 160_000, "kick": 120_000}
const EXITS := {"spin": "arc", "scissors": "boost", "kick": "spring", "dive": "low"}

var land_us := 0
var action := ""
var accent := false
var failed := false

var _jump := ""
var _launch_us := 0
var _started_us := 0
var _confirmed_us := 0
var _up_speed := 0.0
var _dive_us := -1
var _dive_height := 0.0
var _down_us := -1
var _intent := ""
var _pending_accent := false
var _wave_us := -1
var _wave_accent := false


func launch(now_us: int, jump: String, on_beat: bool) -> void:
	_jump = jump
	_launch_us = now_us
	_up_speed = 500.0 if jump == "high" else 400.0
	land_us = now_us + roundi(2_000_000.0 * _up_speed / GRAVITY)
	_dive_us = -1
	cancel()
	_begin(jump, now_us, now_us, on_beat, true)


func height_at(now_us: int) -> float:
	if now_us >= land_us:
		return 0.0
	if _dive_us >= 0:
		var u := float(now_us - _dive_us) / (land_us - _dive_us)
		return _dive_height * (1.0 - u * u)
	var t := (now_us - _launch_us) / 1_000_000.0
	return t * (_up_speed - GRAVITY * 0.5 * t)


func vertical_speed_at(now_us: int) -> float:
	if _dive_us >= 0:
		var duration := (land_us - _dive_us) / 1_000_000.0
		var u := float(now_us - _dive_us) / (land_us - _dive_us)
		return 2.0 * _dive_height * u / duration
	return GRAVITY * (now_us - _launch_us) / 1_000_000.0 - _up_speed


func landing() -> String:
	return "wobble" if failed else EXITS.get(action, "normal")


func press(now_us: int, on_beat: bool) -> Dictionary:
	if now_us >= land_us or _down_us >= 0:
		return {}
	if failed:
		# 抢落地后的救险仍沿已确定的下降轨迹，不重新计算触地时间。
		_begin("save", now_us, now_us, on_beat, true)
		return _result("save", now_us, land_us - now_us)
	if action in ["dive", "save"]:
		return _wave(now_us, now_us, on_beat)

	# 点按资格取按下瞬间。即使抬指时已能接招，也不能把此前的摆臂改成踢腿。
	_down_us = now_us
	_pending_accent = on_beat
	if action == _jump:
		_intent = "scissors" if _jump == "cross" else "spin"
	elif action in ["spin", "scissors"] and _ready_for_move(now_us):
		_intent = "kick"
	else:
		_intent = "wave"
	# 只在按下时检查特技余量。保留这根手指的下划机会和前招的落地姿势。
	if _intent in REQUIRED_US and land_us - now_us <= LAND_PREP_US:
		_intent = ""
	return {}


func advance_to(now_us: int) -> Dictionary:
	if _down_us < 0:
		return {}
	# 留出同一时刻的下划优先权。跨过边界时按边界本身确认，触地则立即确认。
	if now_us > _down_us + TAP_US or now_us >= land_us:
		return release(now_us)
	return {}


func release(now_us: int) -> Dictionary:
	if _down_us < 0:
		return {}
	var started := _down_us
	_down_us = -1
	if _intent.is_empty():
		return {}
	var at_us := mini(now_us, mini(started + TAP_US, land_us))
	if _intent == "wave":
		return _wave(started, at_us, _pending_accent)
	var remaining := land_us - started
	_begin(_intent, started, at_us, _pending_accent, remaining >= REQUIRED_US[_intent])
	return _result(action, at_us, remaining)


func dive(now_us: int) -> Dictionary:
	if _down_us < 0:
		return {}
	if now_us >= land_us or now_us > _down_us + TAP_US:
		return release(now_us)
	# 下划资格看越线时刻。先保存高度和原余量，再替换飞行终点。
	var remaining := land_us - now_us
	_dive_height = height_at(now_us)
	_dive_us = now_us
	land_us = now_us + mini(DIVE_US, remaining)
	_down_us = -1
	_begin("dive", now_us, now_us, _pending_accent, _ready_for_move(now_us))
	return _result(action, now_us, remaining)


func cancel(now_us := -1) -> Dictionary:
	if _down_us >= 0 and now_us >= mini(_down_us + TAP_US, land_us):
		return release(now_us)
	_down_us = -1
	_pending_accent = false
	return {}


func view(now_us: int) -> Dictionary:
	return {
		"action": action, "age_us": now_us - _started_us, "accent": accent,
		"now_us": now_us, "confirmed_us": _confirmed_us,
		"speed": 180.0, "flight_us": now_us - _launch_us, "remaining_us": land_us - now_us,
		"jump": _jump, "failed": failed, "pending": _down_us >= 0,
		"pending_intent": _intent if _down_us >= 0 else "",
		"pending_us": now_us - _down_us if _down_us >= 0 else 0,
		"pending_accent": _down_us >= 0 and _pending_accent,
		"wave_us": now_us - _wave_us if _wave_us >= 0 else -1,
		"wave_accent": _wave_accent,
	}


func _begin(kind: String, started_us: int, confirmed_us: int, on_beat: bool, success: bool) -> void:
	action = kind
	# 接招始终从起势算。单独保留确认时刻，供帧动画衔接未决姿势。
	_started_us = started_us
	_confirmed_us = confirmed_us
	accent = on_beat
	failed = not success
	_wave_us = -1
	_wave_accent = false


func _ready_for_move(now_us: int) -> bool:
	return now_us - _started_us >= READY_US.get(action, 0)


func _wave(started: int, at_us: int, on_beat: bool) -> Dictionary:
	_wave_us = started
	_wave_accent = on_beat
	return _result("wave", at_us, land_us - started)


func _result(kind: String, at_us: int, remaining: int) -> Dictionary:
	return {"action": kind, "success": not failed, "at_us": at_us, "remaining_us": remaining}
