extends SceneTree

## godot --headless --audio-driver Dummy --script res://tools/xiaopai/check_penalty.gd
## 可听歌时单独指定。五秒空闲只用有效游玩时间，不能随音频定位跳变。
const Session := preload("res://demo/skating/play_session.gd")
const END_US := 90_000_000
var game := Session.new()
var beats := PackedInt64Array()
var checks := 0
var failures := 0
var touch := false


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func _input_at(down: bool, time_us: int, song_us: int, valid := true, cancel := false) -> void:
	var event: InputEvent
	if touch:
		event = InputEventScreenTouch.new()
		event.index = 3
	else:
		event = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	event.canceled = cancel
	event.position = Vector2(200, 410)
	_check(game.input(event, time_us, song_us, time_us + 700_000, valid), "游玩接触应被接收")


func _start(count := 4) -> int:
	game.reset(Session.Actor.Mode.SKATES, beats, END_US)
	for i in range(1, count + 1):
		_input_at(true, i * 500_000 - 10_000, i * 500_000 - 10_000)
		_input_at(false, i * 500_000, i * 500_000)
	_check(game.judge.score == count * 100 and game.judge.history.size() == count, "轻点只判初按")
	return game.now_us


func _idle(at: int, expected_delta: int, reliable := true, song_us := 8_000_000) -> void:
	var count := game.judge.history.size()
	var previous := game.judge.score
	game.advance_to(at)
	var delta := game.update_idle(song_us, reliable)
	_check(delta == expected_delta and game.judge.score == previous + delta, "空闲净分 %d" % at)
	_check(count == game.judge.history.size(), "空闲不能伪造按下、松手或漏拍记录")


func _timeouts() -> void:
	var t := _start(10)
	_idle(t + 4_999_999, 0, true, 80_000_000)
	_idle(t + 5_000_000, -100, true, 1_000_000)
	_idle(t + 5_000_000, 0)
	_idle(t + 5_999_999, 0)
	_idle(t + 6_000_000, -100)
	_idle(t + 9_999_999, -300)
	_idle(t + 10_000_000, -100)
	_check(game.judge.score == 400, "连续十秒停手累计扣六次")
	_idle(t + 30_000_000, -400)
	_idle(t + 31_000_000, 0)
	_input_at(true, t + 31_000_001, 3_200_000)
	_check(game.judge.score == 0 and game.judge.history[-1].delta == 0, "最低分为零")

	# 长帧一次结算第 5 至第 10 秒。剩余 0.75 秒应计入下一个周期。
	t = _start(10)
	_idle(t + 10_750_000, -600)
	_idle(t + 10_999_999, 0)
	_idle(t + 11_000_000, -100)


func _ties() -> void:
	# 按下和物理帧的顺序不影响结果。只免除同一微秒刚到期的那笔。
	for frame_first in [false, true]:
		for second in [5, 6, 10]:
			for offset in [-1, 0, 1]:
				var deadline: int = _start(8) + second * 1_000_000 + offset
				var earlier: int = (second - 5) * 100
				if frame_first:
					_idle(deadline, -earlier - (100 if offset >= 0 else 0))
					_idle(deadline, 0)
				_input_at(true, deadline, 5_200_000)
				_check(game.judge.score == 750 - earlier - (100 if offset > 0 else 0),
						"停手 %d 秒临界操作，偏移 %d 微秒" % [second, offset])
				_check(game.judge.history[-1].delta == -50, "拍外输入与已过期的空闲扣分分别结算")
		# 350 分停手 8 秒，最后一笔实际只扣 50 分。第 9 秒时已无分可退。
		for second in [8, 9]:
			_start()
			_input_at(true, 2_090_000, 2_200_000)
			_input_at(false, 2_100_000, 2_210_000)
			var deadline: int = 2_100_000 + second * 1_000_000
			if frame_first:
				_idle(deadline, -350)
			_input_at(true, deadline, 3_000_000)
			_check(game.judge.score == (150 if second == 8 else 100), "只退回到期当刻实际扣掉的分数")
	_start()
	_input_at(true, 7_000_000, 3_000_000)
	_check(game.judge.score == 500, "正好五秒有操作，按下优先")


func _contacts() -> void:
	_start()
	_input_at(true, 6_990_000, 3_000_000)
	_idle(26_990_000, 0)
	_input_at(false, 27_000_000, 8_200_000)
	_check(game.judge.score == 450 and game.judge.history[-1].kind == "release"
			and game.judge.history[-1].delta == -50, "长按跨拍不扣空闲，拍外松开只扣一次")
	_idle(31_999_999, 0)
	_idle(32_000_000, -100)
	_input_at(true, 32_020_000, 3_001_000)
	_check(game.judge.score == 350 and game.judge.history[-1].delta == 0, "重复命中不奖不罚")
	_input_at(false, 40_000_000, 9_200_000, true, true)
	_check(game.judge.score == 350, "取消不产生松手扣分")
	_idle(45_000_000, -100)
	_input_at(true, 46_000_000, 4_000_000)
	_input_at(false, 47_000_000, 4_200_000, false)
	_check(game.judge.score == 350 and not game.judge.history[-1].judged, "不可信松手不扣分")


func _interruptions() -> void:
	_start()
	_idle(6_000_000, 0)
	game.interrupt(6_000_000, 7_000_000)
	_idle(6_000_000, 0)
	_idle(6_999_999, 0)
	_idle(7_000_000, -100)
	_idle(7_750_000, 0)
	game.interrupt(7_750_000, 8_750_000)
	_idle(7_750_000, 0)
	_idle(21_000_000, 0, false)
	_idle(29_000_000, 0)
	_idle(29_249_999, 0)
	_idle(29_250_000, -100)
	_idle(42_000_000, 0, true, END_US)
	_input_at(true, 42_000_001, END_US)
	_check(game.judge.score == 200 and not game.judge.history[-1].judged, "曲终不扣分")
	_start()
	_input_at(true, 3_000_000, 3_000_000)
	game.advance_to(15_000_000)
	game.interrupt(15_000_000, 20_000_000)
	_idle(19_999_999, 0)
	_idle(20_000_000, -100)
	game.reset(Session.Actor.Mode.SKIP, PackedInt64Array(), END_US)
	_idle(22_000_000, 0)
	_input_at(true, 22_000_001, 10_200_000)
	_check(game.judge.score == 0 and not game.judge.history[0].judged, "无拍表时不判拍")


func _initialize() -> void:
	for i in range(1, 180):
		beats.append(i * 500_000)
	for device in [false, true]:
		touch = device
		_timeouts()
		_ties()
		_contacts()
		_interruptions()
	print("PENALTY_CHECKS=", checks, " FAILURES=", failures)
	quit(1 if failures else 0)
