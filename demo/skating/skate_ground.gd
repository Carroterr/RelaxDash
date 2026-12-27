extends RefCounted

## 轮滑地面状态。所有时间都是本局去掉暂停后的整数微秒。
## 在每个输入或走法切换之前先调用 advance_to，取走这一段的水平位移。
const BASE_SPEED := 180.0
const FAST_SPEED := 225.0
const HOLD_US := 220_000
const MIN_STEP_US := 100_000
const CHAIN_US := 420_000
const AUTO_STEP_US := 600_000
const FADE_US := 350_000
const DURATION_US := {
	"push": 140_000,
	"save": 140_000,
	"cross": 360_000,
	"coast": 240_000,
	"normal": 160_000,
	"arc": 400_000,
	"boost": 360_000,
	"spring": 400_000,
	"low": 320_000,
	"wobble": 480_000,
}

var action := "auto"
var speed: float:
	get:
		return FAST_SPEED if action in ["crouch", "coast", "boost"] else BASE_SPEED
var foot: int:
	get:
		return floori(_phase(_now_us)) if action == "auto" else _step_foot

var _now_us := 0
var _started_us := 0
var _accent := false
var _down_us := -1
var _down_accent := false
var _main_press := false
var _tap_us := -1
var _cross_until_us := -1
var _jump := ""
var _step_foot := 0
var _step_start_us := 0
var _step_period_us := AUTO_STEP_US
var _phase_offset := 0.0


func reset(now_us: int) -> void:
	_now_us = now_us
	_started_us = now_us
	action = "auto"
	_accent = false
	_end_contact()
	_tap_us = -1
	_cross_until_us = -1
	_step_foot = 0
	_step_start_us = now_us
	_step_period_us = AUTO_STEP_US
	_phase_offset = 0.0


func advance_to(now_us: int) -> float:
	if now_us <= _now_us:
		return 0.0
	if _down_us >= 0 and action != "crouch" and now_us >= _down_us + HOLD_US:
		_tap_us = -1
		_cross_until_us = -1
		_jump = "high"
		_accent = _down_accent
		_phase_offset = 0.0
		action = "crouch"
		_started_us = _down_us + HOLD_US

	# 即使整段加速都落在同一帧内，也只给实际加速区间增加位移。
	var distance := BASE_SPEED * (now_us - _now_us)
	var end_us := _started_us + int(DURATION_US[action]) if DURATION_US.has(action) else now_us
	if speed == FAST_SPEED:
		var fast_us := mini(end_us, now_us) - maxi(_started_us, _now_us)
		distance += (FAST_SPEED - BASE_SPEED) * fast_us
	if now_us >= end_us and DURATION_US.has(action):
		# 自主循环从画稿的交接姿势接手。只平移步相，不重置玩家的步频和衰减时钟。
		if action == "cross":
			_phase_offset = -_steps(DURATION_US.cross)
		elif action == "push":
			_phase_offset = float(DURATION_US.push) / AUTO_STEP_US - _steps(DURATION_US.push)
		action = "auto"
		_started_us = end_us
	_now_us = now_us
	return distance / 1_000_000.0


## 只在开始新的一步或地面扶稳时返回 true。密点也独立保留长按和上划。
func press(now_us: int, accent: bool) -> bool:
	if _down_us >= 0:
		return false
	_down_us = now_us
	_down_accent = accent
	# 先锁住按下前的资格。第二次按下本身做出的交叉不能用于同指起跳。
	if action in ["coast", "boost", "spring"]:
		_jump = "high"
	elif action == "arc" or now_us <= _cross_until_us:
		_jump = "cross"
	else:
		_jump = "straight"

	# 间隔始终相对上一个已松开的主点。连续密点不会推迟下一次换脚。
	var interval := now_us - _tap_us
	_main_press = _tap_us < 0 or interval >= MIN_STEP_US or action == "wobble"
	if not _main_press:
		return false
	var follow := _tap_us >= 0 and interval <= 1_000_000
	_step_foot = 1 - (_step_foot if follow else foot)
	_step_start_us = now_us
	_step_period_us = maxi(200_000, interval) if follow else AUTO_STEP_US
	_phase_offset = 0.0
	_started_us = now_us
	_accent = accent
	if action == "wobble":
		action = "save"
	elif action in ["arc", "spring", "low"] or (follow and interval <= CHAIN_US):
		action = "cross"
	else:
		action = "push"
	# 交叉画面结束后还可接跳，按下时恰好达到时限也有效。
	_cross_until_us = now_us + CHAIN_US if action == "cross" else -1
	return true


func _end_contact() -> void:
	_down_us = -1
	_down_accent = false
	_main_press = false
	_jump = ""


func release(now_us: int) -> void:
	if _down_us < 0:
		return
	if action == "crouch":
		action = "coast"
		_started_us = now_us
		_step_start_us = now_us + DURATION_US.coast
		_step_period_us = AUTO_STEP_US
	elif _main_press:
		_tap_us = _down_us
	_end_contact()


func cancel(now_us: int) -> void:
	# 暂停也会调用此函数。保留已落地的姿势和时限，取消中的长按不发余速。
	if action == "crouch" or (_main_press and action == "cross"):
		action = "auto"
		_started_us = now_us
		_step_start_us = now_us
		_step_period_us = AUTO_STEP_US
		_cross_until_us = -1
	_end_contact()
	_tap_us = -1


func launch(now_us: int) -> String:
	if _down_us < 0:
		return ""
	var kind := _jump
	var support := _step_foot
	reset(now_us)
	_step_foot = support
	return kind


func land(now_us: int, kind: String, accent: bool) -> void:
	var support := _step_foot
	reset(now_us)
	action = kind
	_accent = accent
	_step_foot = 1 - support if kind == "boost" else support
	_step_start_us = now_us + DURATION_US[kind]


func view(now_us: int) -> Dictionary:
	return {
		"action": action,
		"age_us": now_us - _started_us,
		"foot": foot,
		"phase": _phase(now_us),
		"accent": _accent and action != "auto",
		# 画面可从按下 140 毫秒开始预播压低，实际加速仍由 HOLD_US 控制。
		"hold_us": now_us - _down_us if _down_us >= 0 else -1,
		"hold_foot": _step_foot,
		"hold_accent": _down_accent,
		"speed": speed,
	}


func _phase(now_us: int) -> float:
	var steps := _steps(maxi(0, now_us - _step_start_us)) + _phase_offset
	return fposmod(_step_foot + steps, 2.0)


func _steps(elapsed: int) -> float:
	var steps := float(elapsed) / _step_period_us
	# 步频在 350 毫秒内按 smoothstep 过渡。直接对频率积分，避免逐帧累加误差。
	var fade := elapsed - 1.4 * _step_period_us
	if fade > 0.0 and _step_period_us != AUTO_STEP_US:
		var u := minf(1.0, fade / FADE_US)
		var blend_us := FADE_US * u ** 3 * (1.0 - u * 0.5) + maxf(0.0, fade - FADE_US)
		steps += blend_us * (1.0 / AUTO_STEP_US - 1.0 / _step_period_us)
	return steps
