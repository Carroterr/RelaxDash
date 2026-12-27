extends RefCounted

## 只驱动画面。游玩时间决定高度和摆腿相位，判拍仍使用原始输入时间。
const CEILING := 84.0
const TRAVEL := 3.6
const HANDOFF := 0.9
const CYCLE := 2.4
const TURN := 0.32

var descending := false
var travel := 0.0
var cycle := 0.0
var landing_pose := false
var _last_us: int
var _speed := 1.0
var _hover := 0.0


func _init(time_us: int) -> void:
	_last_us = time_us


func advance_to(time_us: int) -> void:
	if time_us <= _last_us:
		return
	var dt := (time_us - _last_us) / 1_000_000.0
	_last_us = time_us
	var before := travel
	var direction := -1.0 if descending else 1.0
	# 两端的缓动已让竖直速度归零。中途跨线则先卸掉惯性，避免突然掉头。
	if before <= 0.0 or before >= TRAVEL:
		_speed = direction
	var ramp := minf(dt, absf(direction - _speed) * TURN * 0.5)
	var old_speed := _speed
	_speed = move_toward(_speed, direction, dt * 2.0 / TURN)
	var step := ramp * (old_speed + _speed) * 0.5 + (dt - ramp) * direction
	travel = clampf(before + step, 0.0, TRAVEL)
	if travel >= TRAVEL:
		_hover += maxf(0.0, step - (TRAVEL - before))

	# 保持手和车接触的帧可倒放。离开衔接段之后，摆腿才按游玩时间循环。
	if travel <= HANDOFF:
		if before > HANDOFF:
			landing_pose = true
		cycle = 0.0
	elif travel < before:
		# 让落地第一帧和摆腿最后一帧在相同姿势相接，换向时不重置摆腿。
		var remaining := before - HANDOFF
		var finish := roundf(cycle + remaining / CYCLE)
		cycle = fposmod(lerpf(cycle, finish, (before - travel) / remaining), 1.0)
	else:
		var moving := dt if before >= HANDOFF else travel - HANDOFF
		cycle = fposmod(cycle + moving / CYCLE, 1.0)


func altitude(swipe_height: float, pulse: float) -> float:
	# 五次缓动使离地和着地都很轻。满高后只向下漂浮，点按和上划最多收回这点落差。
	var t := travel / TRAVEL
	var lift := t * t * t * (10.0 + t * (6.0 * t - 15.0))
	var dip := 2.0 * (1.0 - cos(_hover * TAU / CYCLE))
	var response := clampf(swipe_height / 60.0 + pulse * 0.45, 0.0, 1.0)
	return clampf((CEILING - dip * (1.0 - response)) * lift, 0.0, CEILING)
