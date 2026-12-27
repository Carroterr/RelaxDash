extends SceneTree

## 独立验证轮滑空中的连续物理与动作。完整鼠标和触摸回放见 check_skating.gd。
const Air := preload("res://demo/skating/skate_air.gd")
const CASES := {
	# 起跳越线、起跳类型、前招按下、目标招式、余量、落地时刻、落地姿势，单位毫秒。
	"A1": [3680, "straight", 0, "spin", 480, 4480, "arc"],
	"A2": [3440, "straight", 0, "spin", 240, 4240, "wobble"],
	"B1": [3680, "cross", 0, "scissors", 480, 4480, "boost"],
	"B2": [3400, "cross", 0, "scissors", 200, 4200, "wobble"],
	"C1": [3560, "straight", 3700, "kick", 360, 4360, "spring"],
	"C2": [3320, "straight", 3460, "kick", 120, 4120, "wobble"],
	"D1": [3560, "straight", 3700, "dive", 320, 4200, "low"],
	"D2": [3720, "straight", 3860, "dive", 480, 4200, "wobble"],
}

var air := Air.new()
var checks := 0
var failures := 0


func _initialize() -> void:
	_physics()
	for shift in [0, 250_000]:
		_replay(shift)
		_limits(shift)
	_sequence()
	_timing()
	_recovery()
	_late_taps()
	_rejected()
	_late_dives()
	print("AIR_CHECKS=", checks, " FAILURES=", failures)
	quit(1 if failures else 0)


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		push_error(label)
		failures += 1


func _tap(us: int, accent := false) -> Dictionary:
	var instant := air.press(us, accent)
	return air.release(us + 40_000) if instant.is_empty() else instant


func _physics() -> void:
	for jump in ["straight", "cross", "high"]:
		air.launch(0, jump, false)
		var speed := 500.0 if jump == "high" else 400.0
		var peak_us := roundi(speed * 1000)
		_check(air.vertical_speed_at(0) == -speed and air.land_us == peak_us * 2, jump)
		_check(air.height_at(peak_us) == (125.0 if jump == "high" else 80.0), "最高点")
		_check(air.vertical_speed_at(peak_us) == 0 and air.height_at(air.land_us) == 0, "抛物线")
		_check(air.height_at(air.land_us - 1) > 0 and air.landing() == "normal", "空跳")
		_check(_tap(80_000).action == ("scissors" if jump == "cross" else "spin"), "起跳派生")
		_check(_tap(350_000).action == "kick" and air.land_us == peak_us * 2, "特技不延长滞空")
	for start in [120_000, 760_000]:
		air.launch(0, "straight", false)
		air.press(start - 40_000, true)
		var h := air.height_at(start)
		var end := mini(800_000, start + 160_000)
		_check(air.dive(start).success and air.land_us == end, "空跳压轮不拖延触地")
		_check(air.height_at(start) == h and air.vertical_speed_at(start) == 0.0, "越线高度连续")
		var mid := roundi((start + end) * 0.5)
		_check(is_equal_approx(air.height_at(mid), h * 0.75), "下降中点")
		_check(air.vertical_speed_at(mid) > 0 and air.height_at(end) == 0, "向下触地")
		_check(air.press(mid, true).action == "wave" and air.dive(mid).is_empty(), "下降期间不可再压轮")
		_check(air.landing() == "low" and air.land_us == end, "并轮不改出口")


func _replay(shift: int) -> void:
	for name in CASES:
		var row: Array = CASES[name]
		air.launch(row[0] * 1000 + shift, row[1], false)
		if row[2] > 0:
			_check(_tap(row[2] * 1000 + shift).success, name + " 前招")
		var us := 4_000_000 + shift
		air.press(us, shift == 0)
		_check(air.view(us).pending and air.view(us).pending_accent == (shift == 0), name + " 起势")
		var intent: String = {"D1": "kick", "D2": "wave"}.get(name, row[3])
		_check(air.view(us).pending_intent == intent, name + " 越线前按原始点按资格起势")
		var move := air.dive(us + 40_000) if row[3] == "dive" else air.release(us + 40_000)
		_check(air.view(us + 40_000).pending_intent == "", name + " 确认后清空前摇")
		_check(move.action == row[3] and move.success == (row[6] != "wobble"), name + " 成败")
		_check(move.remaining_us == row[4] * 1000 and move.at_us == us + 40_000, name + " 确认")
		var state := air.view(us + 55_000)
		_check(state.now_us == us + 55_000 and state.confirmed_us == move.at_us, name + " 实际确认时刻")
		_check(state.age_us == (15_000 if row[3] == "dive" else 55_000), name + " 主动作未重播")
		_check(air.land_us == row[5] * 1000 + shift and air.landing() == row[6], name + " 接续")
		_check(air.accent == (shift == 0), name + " 重音")
		_check(air.advance_to(air.land_us).is_empty(), name + " 触地不重复确认")


func _limits(shift: int) -> void:
	for trick in ["spin", "scissors", "kick"]:
		for shortfall in [0, 1, 1000]:
			air.launch(shift, "cross" if trick == "scissors" else "straight", false)
			if trick == "kick":
				_tap(shift + 50_000)
			var reserve: int = {"spin": 320_000, "scissors": 240_000, "kick": 180_000}[trick]
			var move := _tap(air.land_us - reserve + shortfall, shift == 0)
			_check(move.action == trick and move.success == (shortfall == 0), "E5 " + trick)

			air.launch(shift, "cross" if trick == "scissors" else "straight", false)
			var started := shift + 300_000
			if trick == "kick":
				_tap(shift + 50_000)
			var previous := _tap(started)
			var duration: int = {"spin": 220_000, "scissors": 160_000, "kick": 120_000}[trick]
			var t: int = started + duration - shortfall
			air.press(t - 40_000, false)
			_check(air.dive(t).success == (shortfall == 0), "E5 下划时机 " + trick)
			_check(previous.success and air.land_us == t + 160_000, "抢落地不改前招")


func _sequence() -> void:
	air.launch(0, "straight", false)
	for step in [[140_000, "spin"], [240_000, "wave"], [400_000, "kick"], [540_000, "wave"]]:
		_check(_tap(step[0]).action == step[1], "E6 密点 " + step[1])
	_check(air.action == "kick" and air.landing() == "spring", "摆臂不覆盖踢腿")
	air.launch(0, "straight", false)
	air.press(780_000, true)
	var late := air.advance_to(800_000)
	_check(late.is_empty() and not air.failed and air.action == "straight", "E6 余 20 毫秒只准备着地")
	_check(air.release(820_000).is_empty() and air.landing() == "normal", "E6 无重复确认")
	air.launch(0, "cross", false)
	_tap(100_000)
	_check(_tap(259_999, true).action == "wave", "按下时未换好脚")
	var state := air.view(300_000)
	_check(state.age_us == 200_000 and state.wave_accent and not state.accent, "摆臂独立重音和时限")
	_check(_tap(300_000).action == "kick", "不占用追加机会")


func _timing() -> void:
	for delay in [100_000, 100_001, 101_000]:
		air.launch(0, "straight", false)
		air.press(120_000, true)
		var t: int = 120_000 + delay
		var confirmed := air.advance_to(t)
		var down := air.dive(t)
		if delay == 100_000:
			_check(confirmed.is_empty() and down.action == "dive", "E9 同时下划优先")
		else:
			_check(confirmed.action == "spin" and down.is_empty(), "E9 过时只确认一次点按")
			_check(confirmed.at_us == 220_000 and air.view(t).age_us == delay, "确认时间与起势时间")
	air.launch(0, "high", true)
	air.press(100_000, false)
	_check(air.cancel(199_999).is_empty() and air.action == "high", "E10 取消未决手势")
	_check(air.view(199_999).pending_intent == "", "E10 取消后清空前摇")
	air.press(300_000, false)
	_check(air.cancel(400_000).action == "spin" and air.landing() == "arc", "E10 满 100 时保留特技")
	air.launch(0, "straight", true)
	air.press(700_000, false)
	_check(air.advance_to(800_000).is_empty() and air.dive(800_000).is_empty(), "余 100 毫秒不出招，触地不可下划")
	air.launch(0, "straight", false)
	air.press(100_000, true)
	_check(air.advance_to(250_000).at_us == 200_000, "跨帧确认按等待截止时刻")
	for t in [250_000, 280_000]:
		air.press(t, false)
		_check(air.release(t + 20_000).action == "wave", "E6 提前密点只摆臂")
		var state := air.view(t + 20_000)
		_check(state.age_us == t + 20_000 - 100_000 and state.confirmed_us == 200_000, "摆臂不重启主动作")
	_check(_tap(320_000).action == "kick", "确认延迟和连续摆臂均不推迟接招")


func _recovery() -> void:
	air.launch(3_440_000, "straight", false)
	_check(not _tap(4_000_000, true).success, "E7 转身失败")
	_check(air.press(4_100_000, false).action == "save" and not air.accent, "E7 空中立即扶稳")
	_check(air.dive(4_140_000).is_empty() and air.release(4_160_000).is_empty(), "同指不可再出招")
	_check(air.press(4_180_000, true).action == "wave" and air.landing() == "normal", "救稳后只摆臂")
	_check(air.land_us == 4_240_000, "原时刻触地")
	air.launch(0, "straight", false)
	_tap(140_000)
	air.press(280_000, true)
	_check(not air.dive(320_000).success, "抢落地失败")
	var h := air.height_at(440_000)
	_check(air.press(400_000, true).action == "save" and air.landing() == "normal", "下降期间救稳")
	_check(air.height_at(440_000) == h and air.land_us == 480_000, "救险不改变压轮轨迹")
	air.launch(3_320_000, "straight", false)
	_tap(3_460_000)
	_check(not _tap(4_000_000, true).success and air.action == "kick", "E7 C2 余 120 毫秒踢腿仍失败")
	_check(air.press(4_060_000, false).action == "save", "E7 余 60 毫秒可以救稳")
	_check(air.land_us == 4_120_000 and air.landing() == "normal", "E7 C2 救稳不改触地时间")
	_check(air.press(4_100_000, true).action == "wave" and air.action == "save", "救稳后再按保留小回应")


func _late_taps() -> void:
	# 覆盖直跳、高跳、交叉跳和两种可接踢腿的姿势。
	for route in ["straight", "high", "cross", "spin", "scissors"]:
		for reserve in [1, 20_000, 80_000, 99_999, 100_000, 100_001, 101_000]:
			var jump: String = {"spin": "straight", "scissors": "cross"}.get(route, route)
			air.launch(0, jump, false)
			if route != jump:
				_tap(320_000)
			var end := air.land_us
			var us: int = end - reserve
			var before := air.view(us)
			var exit_kind := air.landing()
			air.press(us, true)
			var pending := air.view(us)
			var label := "E6/E18 %s 余 %d 微秒" % [route, reserve]
			_check(pending.pending and pending.pending_accent, label + " 保留下划资格")
			if reserve <= 100_000:
				_check(pending.pending_intent.is_empty(), label + " 不预播特技")
				var at_us := mini(end, us + 40_000)
				var result := air.advance_to(at_us) if at_us == end else air.release(at_us)
				var state := air.view(at_us)
				_check(result.is_empty() and not state.pending and not state.failed, label + " 不判失败")
				_check(state.action == route and state.accent == before.accent, label + " 保留姿态")
				_check(state.age_us == before.age_us + at_us - us and state.confirmed_us == before.confirmed_us,
					label + " 计时连续")
				_check(air.landing() == exit_kind and air.land_us == end, label + " 保留派生")
			else:
				var result := air.release(us + 40_000)
				_check(not result.success and result.remaining_us == reserve, label + " 仍尝试并判失败")
				_check(air.landing() == "wobble" and air.land_us == end, label + " 不提前着地")
				_check(air.press(end - 1, true).action == "save" and air.landing() == "normal",
					label + " 最后 1 微秒仍可扶稳")


func _rejected() -> void:
	for offset in [40_000, 100_000]:
		air.launch(3_680_000, "straight", false)
		air.press(4_000_000, true)
		_check(air.advance_to(4_000_000 + offset).is_empty(), "E15 错向仍在手势时限内")
		_check(air.cancel().is_empty() and not air.view(4_000_000 + offset).pending, "E15 错向不出招")
		_check(air.dive(4_040_000 + offset).is_empty() and air.release(4_060_000 + offset).is_empty(),
			"E15 同指再下划和抬指都不补招")
		var state := air.view(4_180_000)
		_check(state.age_us == 500_000 and state.confirmed_us == 3_680_000 and not state.failed,
			"E15 保持原起跳进度")
		_check(air.landing() == "normal" and air.land_us == 4_480_000, "E15 保持空跳落地")
	air.launch(0, "straight", false)
	_tap(120_000)
	air.press(350_000, true)
	air.cancel()
	_check(air.landing() == "arc" and air.view(390_000).age_us == 270_000, "E15 拒绝踢腿不覆盖转身")
	_check(_tap(400_000).action == "kick", "E15 新一指仍可踢腿")


func _late_dives() -> void:
	for t in [760_000, 799_999, 800_000, 801_000]:
		air.launch(0, "straight", false)
		air.press(720_000, true)
		_check(air.advance_to(t).is_empty(), "E18 极晚点按不触发转身")
		var result := air.dive(t)
		if t < 800_000:
			_check(result.action == "dive" and result.success and air.landing() == "low", "E18 仍离地可下划")
			_check(air.accent and air.view(t).confirmed_us == t, "E18 下划复用原始按下重音")
		else:
			_check(result.is_empty() and air.landing() == "normal", "E18 过期手势不出招")
		_check(air.land_us == 800_000 and air.release(820_000).is_empty(), "E18 不延时或补判")
