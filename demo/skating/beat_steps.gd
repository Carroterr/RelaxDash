extends RefCounted

## 谱面序号决定连拍，游玩时间只控制表现。轮滑的长按松手由原有加速和收步动作接管。
const Ground := preload("res://demo/skating/skate_ground.gd")
const TRANSFER_US := 168_000
const MOVES := ["push", "cross", "sweep", "flourish"]

var enabled := false
var streak := 0
var quiet := false
var pulse_at := -1
var pulse_stage := 0
var step_at := -1
var step_stage := 0
var step_foot := 0
var _last_index := -1
var _last_input := -1


func break_chain() -> void:
	streak = 0
	quiet = false
	_last_index = -1
	_last_input = -1


func clear(keep_pulse := false) -> void:
	break_chain()
	step_at = -1
	step_stage = 0
	if not keep_pulse:
		pulse_at = -1
		pulse_stage = 0


func respond(result: Dictionary, now_us: int, can_step: bool, preview := false) -> void:
	if not enabled and not preview:
		return
	var interval := now_us - _last_input if _last_input >= 0 else 1_000_001
	_last_input = now_us
	var fresh: bool = result.delta > 0 or preview
	if can_step and fresh:
		var adjacent: bool = _last_index >= 0 and result.beat_index == _last_index + 1
		# 只有无音乐的角色预览允许用操作间隔试四拍动作。
		if preview:
			adjacent = interval >= TRANSFER_US and interval <= 1_000_000
		streak = streak + 1 if adjacent else 1
		_last_index = result.beat_index
	else:
		streak = 0
		_last_index = -1

	if fresh:
		# 新拍总有即时笔触。乱点中碰到的第一拍先保留原步态，下一拍接准即可派生。
		pulse_at = now_us
		pulse_stage = 1 + (streak - 1) % MOVES.size() if streak > 0 else 1
		quiet = streak < 2 and interval < TRANSFER_US
	else:
		quiet = not result.judged or result.accent or interval <= Ground.CHAIN_US
	if not can_step or quiet:
		return
	step_at = now_us
	step_stage = pulse_stage if fresh else 0


func skate_step(now_us: int, foot: int, action: String) -> void:
	if not enabled:
		return
	if action == "save":
		clear(true)
	elif step_at == now_us and not quiet:
		step_foot = foot


func write_view(data: Dictionary, now_us: int) -> void:
	# 保留上次完整动作的起点。重复点按不能使已经开始的交叉或亮相倒回第一帧。
	if step_at >= 0:
		data.beat_step = MOVES[step_stage - 1] if step_stage else "push"
		data.beat_age_us = now_us - step_at
		data.beat_foot = step_foot
		data.beat_accent = step_stage > 0
		data.beat_quiet = quiet
	if quiet and _last_input >= 0 and data.soft_us < 0:
		data.beat_touch_us = now_us - _last_input
		data.beat_touch_hit = data.accent
