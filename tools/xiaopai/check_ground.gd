extends SceneTree

## godot --headless --script res://tools/xiaopai/check_ground.gd
## 直接输入物理时刻。上划的方向与距离由手势检查覆盖。
const Ground := preload("res://demo/skating/skate_ground.gd")
var _g := Ground.new()
var _checks := 0
var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error(label)


func _press(t: int, accent := false) -> bool:
	_g.advance_to(t)
	return _g.press(t, accent)


func _release(t: int) -> void:
	_g.advance_to(t)
	_g.release(t)


func _jump(t: int) -> String:
	_g.advance_to(t)
	return _g.launch(t)


func _steps() -> void:
	_g.reset(0)
	_g.advance_to(599_999)
	_check(_g.foot == 0, "自主步尚未换脚")
	_g.advance_to(600_000)
	_check(_g.foot == 1, "自主步换脚")
	_g.reset(0)
	var times := [0, 180_000, 360_000, 780_000, 1_201_000]
	for i in times.size():
		var t: int = times[i]
		_press(t, i % 2 == 0)
		_check(_g.action == ("push" if i in [0, 4] else "cross"), "E1 落脚 %d" % i)
		_check(_g.foot == 1 - i % 2, "E1 支撑脚 %d" % i)
		_check(_g.view(t).accent == (i % 2 == 0), "E1 重音 %d" % i)
		_release(t + 40_000)
	_g.advance_to(1_341_000)
	_check(_g.action == "auto" and not _g.view(1_341_000).accent, "蹬滑重音只持续 140 毫秒")
	_g.advance_to(2_200_000)
	var phase: float = _g.view(2_200_000).phase
	_g.advance_to(3_400_000)
	_check(is_equal_approx(phase, _g.view(3_400_000).phase), "E1 自主步频恢复")
	for span in [120_000, 500_000, 1_000_000, 1_000_001]:
		_g.reset(0)
		_press(0)
		_release(40_000)
		_press(span)
		_release(span + 40_000)
		var step := maxi(span, 200_000) if span <= 1_000_000 else 600_000
		var before: float = _g.view(span + 40_000).phase
		_g.advance_to(span + 80_000)
		var delta := fposmod(_g.view(span + 80_000).phase - before, 2.0)
		_check(is_equal_approx(delta, 40_000.0 / step), "步时 %d" % span)


func _handoff() -> void:
	for gap in [100_000, 220_000, 375_000, 420_000, 420_001, 666_667, 1_000_000, 1_000_001]:
		for support in [0, 1]:
			_g.reset(0)
			# 变换第一次按下前的自主步相，覆盖两只支撑脚。
			var base: int = support * 600_000
			_press(base)
			_release(base + 40_000)
			_press(base + gap)
			_release(base + gap + 40_000)
			var step_foot := _g.foot
			var crossed: bool = gap <= 420_000
			var end: int = base + gap + (360_000 if crossed else 140_000)
			_g.advance_to(end - 1)
			_check(_g.action == ("cross" if crossed else "push"), "动作时限前一微秒 %d" % gap)
			_g.advance_to(end)
			_check(_g.action == "auto" and _g.foot == step_foot, "回到同脚自主 %d" % gap)
			var target := step_foot + (0.0 if crossed else 140.0 / 600.0)
			_check(is_equal_approx(_g.view(end).phase, target), "画稿交接步相 %d" % gap)
			_g.advance_to(end + 20_000)
			var delta := fposmod(_g.view(end + 20_000).phase - target, 2.0)
			_check(delta > 0.0 and delta <= 0.100001, "交接后继续平滑前进 %d" % gap)
			# 同一段只推进一次，越过交接帧后应落在相同步相。
			_g.reset(0)
			_press(base)
			_release(base + 40_000)
			_press(base + gap)
			_release(base + gap + 40_000)
			_g.advance_to(end + 20_000)
			_check(is_equal_approx(_g.view(end + 20_000).phase, target + delta), "跳帧交接 %d" % gap)


func _chain() -> void:
	_g.reset(0)
	_press(0)
	_release(40_000)
	_press(100_000)
	_check(_g.action == "cross" and _jump(140_000) == "straight", "同指起势不能制造交叉跳")
	for gap in [359_999, 360_000, 360_001, 375_000, 420_000, 420_001]:
		_g.reset(0)
		_press(0)
		_release(40_000)
		_press(180_000)
		_release(220_000)
		_press(180_000 + gap)
		var expected := "cross" if gap <= 420_000 else "straight"
		_check(_jump(220_000 + gap) == expected, "交叉跳锁定 %d" % gap)
	_g.land(0, "arc", true)
	_press(120_000)
	_check(_jump(340_000) == "high", "长按高跳优先于交叉跳")
	_check(_g.launch(340_000) == "", "起跳手指不能再起跳")


func _hold() -> void:
	for duration in [219_000, 219_999]:
		_g.reset(0)
		_press(0, true)
		_release(duration)
		_check(_g.speed == 180 and _g.action == "auto", "E2 未满长按 %d" % duration)
		_check(_g.view(duration).hold_us == -1, "松手清除预压低")
		_press(duration + 1)
		_check(_jump(duration + 2) == "straight", "提前松手无余速和高跳")
	_g.reset(0)
	_press(0, true)
	var foot := _g.foot
	for t in [0, 139_999, 140_000, 219_999, 220_000]:
		_g.advance_to(t)
		var data := _g.view(t)
		_check(data.hold_us == t and data.hold_foot == foot and data.hold_accent, "按住时长与脚 %d" % t)
		_check(data.speed == (180 if t < 220_000 else 225), "E2 预压低不提前加速 %d" % t)
	_check(_g.action == "crouch" and _g.view(220_000).age_us == 0, "E2 长按临界")
	_check(_jump(220_000) == "high" and _g.speed == 180, "E2 同指高跳")
	for delay in [239_000, 239_999, 240_000, 241_000]:
		_g.reset(0)
		_press(0)
		_release(220_000)
		_check(_g.action == "coast" and _g.speed == 225, "E2 压低松手 %d" % delay)
		_press(220_000 + delay)
		_check(_g.action == "push" and _g.speed == 180, "E2 按下即结束余速 %d" % delay)
		var expected := "high" if delay < 240_000 else "straight"
		_check(_jump(260_000 + delay) == expected, "E2 余速锁定 %d" % delay)


func _dense() -> void:
	_g.reset(0)
	_check(_press(0, true), "首个按下是主点")
	_release(20_000)
	for t in [40_000, 80_000, 99_999]:
		_g.advance_to(t)
		var before := _g.view(t)
		_check(not _press(t), "密点不重播蹬滑 %d" % t)
		_release(t)
		_check(_g.view(t) == before, "密点不换脚、步相和原重音 %d" % t)
	_check(_press(100_000) and _g.action == "cross", "距主点恰好 100 毫秒可交叉")
	_release(120_000)
	_g.advance_to(150_000)
	var crossed := _g.view(150_000)
	_check(not _press(150_000, true), "密点不重播交叉")
	_release(150_000)
	_check(_g.view(150_000) == crossed, "密点不改交叉脚和重音")
	_press(520_001)
	_check(_g.action == "push" and _jump(560_001) == "straight", "密点不延长连点或交叉跳资格")
	_g.reset(0)
	for i in 16:
		var t := i * 20_000
		_check(_press(t) == (i % 5 == 0), "连续密点按上个主点计时 %d" % t)
		_release(t + 10_000)
	_g.reset(0)
	_press(0)
	_release(10_000)
	_press(90_000)
	_check(_jump(130_000) == "straight", "密点上划不吞直跳")
	for gap in [219_999, 220_000]:
		_g.reset(0)
		_press(0)
		_release(40_000)
		_press(100_000)
		_release(140_000)
		var foot := _g.foot
		_check(not _press(170_000, true), "交叉后密点按住")
		_g.advance_to(310_000)
		var held := _g.view(310_000)
		_check(held.action == "cross" and held.age_us == 210_000 and not held.accent,
				"交叉按原时钟和原重音继续")
		_check(held.hold_us == 140_000 and held.hold_foot == foot and held.hold_accent,
				"密点有独立的按住时长和重音")
		_g.advance_to(170_000 + gap)
		var charged := _g.view(170_000 + gap)
		_check(charged.accent == (gap == 220_000), "密点满 220 毫秒后使用新重音")
		_check(_jump(170_000 + gap) == ("high" if gap == 220_000 else "cross"),
				"密点同指上划 %d" % gap)
	_g.reset(0)
	_press(0)
	_release(10_000)
	_press(20_000)
	_release(240_000)
	_check(_g.action == "coast" and _g.speed == 225, "密点蓄力松开给余速")
	_g.land(250_000, "wobble", false)
	_check(_press(250_000) and _g.action == "save", "触地当刻立即扶稳")
	_release(260_000)
	_check(not _press(270_000) and _g.action == "save", "密点不打断扶稳")
	_check(_jump(310_000) == "straight", "扶稳后仍可密点上划")


func _landings() -> void:
	# 触地时间、首次按下后的姿势、同指上划结果。每种姿势同时检查首尾微秒。
	var cases := [
		["normal", 160_000, "push", "straight"],
		["arc", 400_000, "cross", "cross"],
		["boost", 360_000, "push", "high"],
		["spring", 400_000, "cross", "high"],
		["low", 320_000, "cross", "straight"],
		["wobble", 480_000, "save", "straight"],
	]
	for row in cases:
		var kind: String = row[0]
		var end: int = row[1]
		for offset in [0, 100_000, 180_000, end - 1, end]:
			_g.land(4_240_000, kind, true)
			var t: int = 4_240_000 + offset
			_g.advance_to(t)
			_check(_g.action == (kind if offset < end else "auto"), "%s 时限 %d" % [kind, offset])
			_press(t)
			_check(_g.action == (row[2] if offset < end else "push"), "%s 落地接招 %d" % [kind, offset])
			_check(_g.speed == 180, "%s 接管速度 %d" % [kind, offset])
			_check(_jump(t + 40_000) == (row[3] if offset < end else "straight"),
					"%s E3/E4/E7 上划 %d" % [kind, offset])
	_g.land(0, "wobble", false)
	_press(100_000)
	_release(140_000)
	_press(200_000)
	_check(_g.action == "cross", "地面救险后轻点能交叉")
	_g.land(0, "wobble", true)
	_press(200_000)
	_g.advance_to(420_000)
	_check(_g.action == "crouch", "地面救险后长按能压低")


func _movement() -> void:
	for stride in [1_000_000, 16_667, 8_333]:
		_g.reset(0)
		_press(0)
		var distance := 0.0
		for t in range(0, 500_000, stride):
			distance += _g.advance_to(t)
		distance += _g.advance_to(500_000)
		_g.release(500_000)
		for t in range(500_000, 1_000_000, stride):
			distance += _g.advance_to(t)
		distance += _g.advance_to(1_000_000)
		_check(absf(distance - (180 + 45 * 0.52)) < 0.000001, "长按和余速位移 %d" % stride)
		_g.land(1_000_000, "boost", true)
		_check(_g.speed == 225, "换脚蹬出速度")
		_check(is_equal_approx(_g.advance_to(2_000_000), 180 + 45 * 0.36), "蹬出加速位移")
		_check(_g.action == "auto" and _g.speed == 180, "蹬出后恢复")


func _interruptions() -> void:
	_g.reset(0)
	_press(0)
	_release(40_000)
	_g.cancel(40_000)
	_press(80_000)
	_check(_g.action == "push", "暂停清空连点")
	_g.advance_to(400_000)
	_g.cancel(400_000)
	_release(400_000)
	_check(_g.action == "auto" and _g.speed == 180, "取消压低不赠余速")
	_press(440_000)
	_check(_jump(480_000) == "straight", "恢复后不继承高跳")
	_g.land(0, "wobble", true)
	_g.advance_to(100_000)
	_g.cancel(100_000)
	_g.advance_to(479_999)
	_check(_g.action == "wobble", "暂停取消手势不提前结束失衡")
	_g.reset(0)
	_press(0)
	_check(_g.action == "push", "换走法清除失衡")
	_release(20_000)
	_press(100_000)
	_g.cancel(100_000)
	_check(_g.view(100_000).hold_us == -1, "取消后无按住指针")
	_press(110_000)
	_check(_jump(150_000) == "straight", "未完成交叉取消后不留起跳资格")
	_g.reset(0)
	_press(0)
	_release(20_000)
	_press(100_000)
	_release(120_000)
	_press(150_000)
	_g.cancel(150_000)
	_release(160_000)
	_check(_g.action == "cross", "密点取消不打断已确认交叉")
	_press(490_000)
	_check(_g.action == "push" and _jump(530_000) == "cross", "暂停清连点，保留已完成的交叉资格")


func _run() -> void:
	_steps()
	_handoff()
	_chain()
	_hold()
	_dense()
	_landings()
	_movement()
	_interruptions()
	print("GROUND_CHECKS=", _checks, " FAILURES=", _failures)
	quit(1 if _failures else 0)
