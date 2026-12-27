extends RefCounted

## 跳跳杆只接收已经得分的新拍。按下与合格长按松手共用同一条空中轨迹。
## 每次从最近一次命中的位置、转角和游玩时刻直接取样，画面帧率不决定动作进度。
const PEAK := 56.0
const FALL_US := 300_000
const DEFAULT_BEAT_US := 500_000

var active := false
var height := 0.0
var turns := 0.0
var landing_us := 0

var _hit_us := 0
var _beat_us := 0
var _start_height := 0.0
var _start_turns := 0.0
var _finish_turns := 0.0


func reset() -> void:
	active = false
	height = 0.0
	turns = 0.0
	landing_us = 0


func hit(now_us: int, interval_us: int) -> void:
	advance_to(now_us)
	_hit_us = now_us
	_beat_us = clampi(interval_us if interval_us > 0 else DEFAULT_BEAT_US, 300_000, 900_000)
	landing_us = now_us + _beat_us + FALL_US
	_start_height = height
	_start_turns = turns
	# 刚过正面不足 1/8 圈时合并密集输入。否则越过下一个正面再收势。
	# 目标只取决于此刻朝向，连续点击不会留下待补播的整圈。
	_finish_turns = floorf(turns + 0.875) + 1.0
	active = true


func advance_to(now_us: int) -> void:
	if not active:
		return
	if now_us >= landing_us:
		active = false
		height = 0.0
		turns = _finish_turns
		return

	var elapsed := float(maxi(0, now_us - _hit_us))
	var phase := elapsed / (_beat_us + FALL_US)
	# 命中后立刻加速，末段放慢，着地前始终正转。
	var spin := phase * (1.45 - 0.45 * phase * phase)
	turns = lerpf(_start_turns, _finish_turns, spin)

	# 初次离地用 200 毫秒，半空再点时只需小幅提身。下一拍附近仍离地 46 像素，
	# 即使前一拍早 90 毫秒、后一拍晚 90 毫秒，也能在最后 300 毫秒内接续。
	var rise_us := lerpf(200_000.0, 90_000.0, _start_height / PEAK)
	if elapsed < rise_us:
		var rise := elapsed / rise_us
		height = lerpf(_start_height, PEAK, rise * (2.0 - rise))
	else:
		var arc := PEAK - 10.0 * smoothstep(rise_us, _beat_us, elapsed)
		height = arc * (1.0 - smoothstep(_beat_us, _beat_us + FALL_US, elapsed))
