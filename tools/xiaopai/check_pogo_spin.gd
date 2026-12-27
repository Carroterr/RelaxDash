extends SceneTree

## godot --headless --audio-driver Dummy --script res://tools/xiaopai/check_pogo_spin.gd
const Spin := preload("res://demo/skating/pogo_spin.gd")
const START := 4_500_000_000
var checks := 0
var failures := 0


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures <= 10:
			push_error(label)


func _single(beat: int) -> void:
	var model := Spin.new()
	model.hit(START, beat)
	var end := START + beat + 300_000
	_check(model.active and model.landing_us == end, "命中当帧起转")
	model.advance_to(START + 16_667)
	_check(model.height > 6.0 and roundi(model.turns * 24.0) >= 1, "第一帧能看见起跳和转向")
	model.advance_to(START + 200_000)
	_check(is_equal_approx(model.height, 56.0), "起跳后 200 毫秒达到顶点")
	model.advance_to(START + beat)
	_check(is_equal_approx(model.height, 46.0) and model.turns < 1.0, "下一主拍仍在空中转动")
	model.advance_to(end - 8_000)
	_check(model.active and model.height > 0.0 and model.height < 0.2, "最后 8 毫秒贴近地面")
	model.advance_to(end)
	_check(not model.active and model.height == 0.0 and model.turns == 1.0, "单拍转一圈整后落地")
	model.hit(end, beat)
	model.advance_to(end + 1_400_000)
	_check(not model.active and model.turns == 2.0, "着地当刻能再跳，跳帧仍能落稳")
	model.hit(end + 2_000_000, beat)
	model.advance_to(end + 2_200_000)
	model.reset()
	model.advance_to(end + 2_500_000)
	_check(not model.active and model.height == 0.0 and model.turns == 0.0
			and model.landing_us == 0, "换曲和切换走法都能立即清理旧轨迹")


func _chain(beat: int, error: int, fps: int) -> void:
	var model := Spin.new()
	var sparse := Spin.new()
	var last_time := START
	var first := START
	for i in 12:
		# 每拍交替落在判定窗两端。另一个模型完全跳过中间的画面采样。
		var now := first + i * beat + (error if i % 2 else -error)
		if i > 0:
			var count := ceili(float(now - last_time) * fps / 1_000_000.0)
			for j in range(1, count + 1):
				var angle := model.turns
				model.advance_to(last_time + roundi(float(now - last_time) * j / count))
				_check(model.active and model.height > 0.0 and model.height <= 56.0,
						"连续踩拍不触地也不叠高")
				_check(model.turns > angle, "空中持续正转，不反转也不停转")
			_check(model.height >= 15.0, "判定窗两端相邻的两次命中仍留足接续空间")
		var before := Vector2(model.turns, model.height)
		model.hit(now, beat)
		sparse.hit(now, beat)
		_check(Vector2(model.turns, model.height) == before, "续转瞬间不跳变")
		_check(model.turns == sparse.turns and model.height == sparse.height, "渲染频率不影响接力")
		model.advance_to(now)
		_check(Vector2(model.turns, model.height) == before, "暂停或同帧重复采样不推进")
		last_time = now
	model.advance_to(last_time + beat + 300_000)
	_check(not model.active and model.height == 0.0 and model.turns == 12.0,
			"正常连续新拍约每拍一圈，停手后收势落地")


func _dense() -> void:
	var model := Spin.new()
	var t := START
	for i in 120:
		model.hit(t, 120_000)
		t += 30_000
		model.advance_to(t)
	var angle := model.turns
	model.advance_to(t + 600_000)
	_check(not model.active and model.height == 0.0 and model.turns == floorf(model.turns)
			and model.turns - angle < 2.0, "极密输入也不排队补播")
	model.hit(t + 1_000_000, 0)
	model.advance_to(t + 1_800_000)
	_check(not model.active and model.height == 0.0, "无下一拍间隔时正常收势")


func _initialize() -> void:
	for beat in [375_000, 666_667]:
		_single(beat)
		for error in [-90_000, 0, 90_000]:
			for fps in [30, 60, 120]:
				_chain(beat, error, fps)
	_dense()
	print("POGO_SPIN_CHECKS=", checks, " FAILURES=", failures)
	quit(1 if failures else 0)
