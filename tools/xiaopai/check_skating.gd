extends SceneTree

## 轮滑策划 §8 的确定性回放。-- --trace 打印逐次判拍，-- --rates 额外核对五种画面采样频率。
const Session := preload("res://demo/skating/play_session.gd")
const Mode := Session.Actor.Mode
const POINT := Vector2(180, 480)
const ROUNDS := {
	# 依次为操作、招式、自然余量、触地时间、出口及原时序和延后 250 毫秒时逐次实得的分差。
	"A1": [[[3640, "up"], [4000]], "spin", 480, 4480, "arc", [0, 100], [0, 0]],
	"A2": [[[3400, "up"], [4000]], "spin", 240, 4240, "wobble", [0, 100], [0, 0]],
	"B1": [[[3260], [3440], [3640, "up"], [4000]], "scissors", 480, 4480, "boost",
		[0, 100, -50, 100], [100, -50, -50, 0]],
	"B2": [[[2980], [3160], [3360, "up"], [4000]], "scissors", 200, 4200, "wobble",
		[100, -50, -50, 100], [0, 100, -50, -50]],
	"C1": [[[3520, "up"], [3700], [4000]], "kick", 360, 4360, "spring",
		[100, -50, 100], [0, 100, -50]],
	"C2": [[[3280, "up"], [3460], [4000]], "kick", 120, 4120, "wobble",
		[0, 100, 100], [100, -50, -50]],
	"D1": [[[3520, "up"], [3700], [4000, "down"]], "dive", 320, 4200, "low",
		[100, -50, 100], [0, 100, -50]],
	"D2": [[[3680, "up"], [3860], [4000, "down"]], "dive", 480, 4200, "wobble",
		[0, 0, 100], [100, -50, -50]],
}

var run := Session.new()
var actor: Session.Actor
var touch := false
var profile := "normal"
var label := ""
var checks := 0
var failures := 0
var trace := false
var sample_hz := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, detail: String) -> void:
	checks += 1
	if not ok:
		push_error("%s %s %s" % [label, profile, detail])
		failures += 1


func _begin(test: String, mode := Mode.SKATES) -> void:
	label = test + (" touch" if touch else " mouse")
	var beats := PackedInt64Array()
	if profile != "silent":
		for i in range(1, 17):
			beats.append(i * 500_000)
	run.reset(mode, beats, 40_000_000)


func _tick(ms: int) -> void:
	var target := ms * 1000
	if sample_hz > 0:
		# 在同一局的绝对时钟上取样，不把每次输入当成新一帧的起点。
		var frame := floori(run.now_us * sample_hz / 1_000_000.0) + 1
		var at_us := roundi(frame * 1_000_000.0 / sample_hz)
		while at_us < target:
			run.advance_to(at_us)
			actor.show_skates(run.view())
			frame += 1
			at_us = roundi(frame * 1_000_000.0 / sample_hz)
	elif profile in ["sparse", "skip", "fast"]:
		var period := 200_000 if profile == "sparse" else 16_667
		while run.now_us + period < target:
			run.advance_to(run.now_us + period)
			var view := run.view()
			if profile == "skip" and (view.action == "spin" or view.get("pending_intent") == "spin"):
				continue
			if profile == "fast":
				view.age_us *= 3
				if view.airborne:
					view.pending_us *= 3
					if view.wave_us >= 0:
						view.wave_us *= 3
				else:
					view.phase *= 3
			actor.show_skates(view)
	run.advance_to(target)


func _event(kind: String, ms: int, offset := Vector2.ZERO, finger := 0, device := 0) -> void:
	_tick(ms)
	_dispatch(kind, ms * 1000, offset, finger, device)


func _dispatch(kind: String, us: int, offset := Vector2.ZERO, finger := 0, device := 0) -> void:
	var event: InputEvent
	if kind == "move":
		if touch:
			var drag := InputEventScreenDrag.new()
			drag.index = finger
			event = drag
		else:
			var motion := InputEventMouseMotion.new()
			motion.button_mask = MOUSE_BUTTON_MASK_LEFT
			event = motion
	else:
		if touch:
			var tap := InputEventScreenTouch.new()
			tap.index = finger
			event = tap
		else:
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			event = click
		event.pressed = kind == "press"
		event.canceled = kind == "cancel"
	event.position = POINT + offset
	event.device = device
	run.input(event, us, us, 123_456_789 + us)


func _do(ms: int, kind := "tap") -> void:
	_event("press", ms)
	if kind == "tap":
		_event("release", ms + 40)
	else:
		var offset := Vector2(0, -40 if kind == "up" else 40)
		_event("move", ms + 40, offset)
		_event("release", ms + 60, offset)


func _play(name: String, shift := 0) -> void:
	_begin(name + "+%d" % shift)
	for step in ROUNDS[name][0]:
		_do(step[0] + shift, step[1] if step.size() > 1 else "tap")


func _check_clip(key: String) -> void:
	# 使用同一批鼠标和触摸事件核对真实成帧，保留跳帧和变速组的独立采样。
	if profile in ["normal", "silent"]:
		actor.show_skates(run.view())
		var pose = actor.get_node("SkatePose")
		_check(pose.animation == key and pose.has_art(), "画面期望 %s，实际 %s" % [key, pose.animation])


func _replay(name: String, shift: int) -> void:
	_play(name, shift)
	var row: Array = ROUNDS[name]
	var move: Dictionary = run.actions.back()
	var success: bool = row[4] != "wobble"
	_check(move.action == row[1] and move.success == success, "动作成败")
	_check(move.at_us == (4040 + shift) * 1000 and move.remaining_us == row[2] * 1000, "确认时间和余量")
	_check(run.view().accent == (shift == 0 and profile != "silent"), "踩拍重音")
	var suffix := ".hit" if shift == 0 and profile != "silent" else ".free"
	var shot: String = ("a." if success else "a.fail.") + row[1]
	if success and row[1] == "scissors":
		shot += "." + str(run.ground.foot)
	_check_clip(shot + suffix)
	var points: Array = row[5 if shift == 0 else 6]
	var total := 0
	_check(run.judge.history.size() == points.size(), "每次按下只判一次")
	for i in points.size():
		var record: Dictionary = run.judge.history[i]
		var expected_us: int = (row[0][i][0] + shift) * 1000
		var expected := 0 if profile == "silent" else int(points[i])
		total += expected
		_check(record.song_us == expected_us and record.ticks_us == expected_us + 123_456_789, "原始时刻")
		_check(record.delta == expected, "逐次加减分 %d" % i)
		if profile == "silent":
			_check(not record.judged and not record.accent, "未判拍")
		else:
			@warning_ignore("integer_division")
			var nearest := ((expected_us + 249_999) / 500_000) * 500_000
			_check(record.judged and record.beat_us == nearest and record.error_us == expected_us - nearest
				and record.accent == (absi(expected_us - nearest) <= 90_000), "目标、早晚和重音")
	var landing: int = row[3] + shift
	_tick(landing - 1)
	_check(run.airborne and run.height > 0, "未提前触地")
	_tick(landing)
	_check(not run.airborne and run.height == 0 and run.ground.action == row[4], "落地接续")
	var exit_pose: String = "g." + row[4]
	if not success:
		exit_pose += "." + row[1]
	elif row[4] in ["arc", "boost"]:
		exit_pose += "." + str(run.ground.foot)
	_check_clip(exit_pose + suffix)
	if trace and profile == "normal":
		print(label, " ", JSON.stringify({"beats": run.judge.history, "actions": run.actions}))
	_tick(landing + 480)
	_check(run.ground.action == "auto" and run.judge.score == total, "回到自主，自动动作不改分")
	_check_clip("g.auto")


func _ground_combos() -> void:
	_begin("E1")
	var steps := []
	for t in [0, 180, 360, 720, 1081, 1501, 1922]:
		_do(t)
		steps.append(run.ground.action)
	_check(steps == ["push", "cross", "cross", "cross", "cross", "cross", "push"], "360、361、420 连点，421 单蹬")
	_tick(3000)
	_check(run.ground.action == "auto" and not run.airborne, "停手恢复")
	for dy in [15, 16]:
		_begin("E2")
		_event("press", 100)
		_event("move", 140, Vector2(0, -dy))
		_check(run.airborne == (dy == 16), "上移 %d" % dy)
	_begin("E2")
	_event("press", 0)
	_event("release", 219)
	_check(run.ground.speed == 180.0 and run.ground.action != "coast", "219ms 未加速、无余速")
	_begin("E2")
	_event("press", 500)
	_tick(719)
	_check(run.ground.speed == 180.0, "最后一毫秒仍未加速")
	_tick(720)
	_check(run.ground.speed == 225.0, "220ms 加速")
	_event("move", 720, Vector2(0, -16))
	_tick(1220)
	_check(run.view().jump == "high" and is_equal_approx(run.height, 125), "同指高跳及顶点")
	for gap in [239, 240, 241]:
		_begin("E2")
		_event("press", 500)
		_tick(2499)
		_check(run.judge.score == 100 and run.judge.history.size() == 1, "按住跨过三拍不自动加分")
		_event("release", 2500)
		_check(run.judge.score == 200 and run.judge.history.size() == 2
				and run.judge.history.back().kind == "release" and run.judge.history.back().delta == 100,
				"长按松手踩到后续主拍只再加一次分")
		_do(2500 + gap, "up")
		_check(run.view().jump == ("high" if gap == 239 else "straight"), "余速 %d" % gap)
	_play("A1")
	_do(4660, "up")
	_check(run.view().jump == "cross", "E3 弧滑接交叉跳")
	_do(4900)
	_tick(5500)
	_check(run.ground.action == "boost" and run.ground.speed == 225.0, "E3 剪刀蹬出")
	_do(5680, "up")
	_check(run.view().jump == "high", "E3 接高跳")
	_play("A1")
	_do(4880, "up")
	_check(run.view().jump == "straight", "E3 弧滑 400ms 已过期")
	for name in ["C1", "D1"]:
		var landing: int = ROUNDS[name][3]
		_play(name)
		_do(landing + 100, "up")
		_check(run.view().jump == ("high" if name == "C1" else "straight"), "E4 出口起跳")
		_play(name)
		_do(landing + 100)
		_check(run.ground.action == "cross", "E4 出口接交叉")


func _tricks() -> void:
	for shift in [0, 250]:
		for offset in [0, 1]:
			var takeoff: int = 3000 + shift
			for trick in ["spin", "scissors", "kick", "dive"]:
				_begin("E5 " + trick)
				if trick == "scissors":
					_do(takeoff - 440)
					_do(takeoff - 240)
				_do(takeoff - 40, "up")
				match trick:
					"spin":
						_do(takeoff + 480 + offset)
					"scissors":
						_do(takeoff + 560 + offset)
					"kick":
						_do(takeoff + 200)
						_do(takeoff + 620 + offset)
					"dive":
						_do(takeoff + 200)
						_do(takeoff + 380 - offset, "down")
				_check(run.view().action == trick and run.view().failed == (offset == 1), "时机边界")
	_begin("E6")
	_do(2960, "up")
	var moves := []
	for ms in [3140, 3240, 3400, 3540]:
		_do(ms)
		moves.append(run.actions.back().action)
	_check(moves == ["spin", "wave", "kick", "wave"] and run.judge.history.size() == 5, "密点")
	for delay in [699, 700, 780]:
		_begin("E6 迟点 %d" % delay)
		_do(2960, "up")
		_do(3000 + delay)
		_tick(3840)
		_check(run.ground.action == ("wobble" if delay == 699 else "normal")
			and run.judge.history.size() == 2, "极晚点不强开转身或补地面")
		_check(run.actions.back().at_us == 3_800_000 and run.actions.back().landing, "正常落地不推迟")
	_play("C2")
	_do(4060)
	_check(run.air.action == "save" and not run.air.failed, "E7 触地前 60 毫秒仍可救稳")
	_tick(4120)
	_check(run.ground.action == "normal" and run.judge.score == 200
		and run.judge.history.back().accent and run.judge.history.back().delta == 0, "E7 同拍救稳不重复加分")
	for rescue in ["air", "ground", "auto", "jump"]:
		_play("A2")
		match rescue:
			"air":
				_do(4100)
				_tick(4240)
				_check(run.ground.action == "normal", "E7 空中救险")
			"ground":
				_do(4340)
				_check(run.ground.action == "save", "E7 地面扶稳")
			"auto":
				_tick(4719)
				_check(run.ground.action == "wobble", "E7 未提前回正")
				_tick(4720)
				_check(run.ground.action == "auto", "E7 自行回正")
			"jump":
				_do(4340, "up")
				_check(run.airborne and run.view().jump == "straight", "E7 扶稳立即再跳")
		_check(run.judge.score == (100 if rescue == "auto" else 50)
			and run.judge.history[1].delta == 100, "E7 保留原得分，拍外救稳另扣 50 分")


func _inputs() -> void:
	for ms in [3909, 3910, 4090, 4091]:
		_begin("E8")
		_do(ms)
		var hit := absi(ms - 4000) <= 90
		_check(run.judge.score == (100 if hit else 0) and run.judge.history.back().accent == hit, "早晚窗口")
	_begin("E8")
	for ms in [3910, 4000, 4090, 4500]:
		_event("press", ms)
		_event("press", ms + 1, Vector2.ZERO, 0, InputEvent.DEVICE_ID_EMULATION)
		if touch:
			_event("press", ms + 2, Vector2.ZERO, 1)
			_event("release", ms + 3, Vector2.ZERO, 1)
		_event("release", ms + 40)
		_check(run.judge.history.back().accent, "重复保留踩拍表现")
	_check(run.judge.score == 200 and run.judge.history.size() == 4, "额外来源与重复计分")
	for elapsed in [100, 101]:
		for source in ["move", "release"]:
			_begin("E9 " + source)
			_do(2960, "up")
			_event("press", 3200)
			_event(source, 3200 + elapsed, Vector2.DOWN * 16)
			_tick(3350)
			_check(run.view().action == ("dive" if elapsed == 100 else "spin"), "下划优先级")
			_check(run.judge.history.size() == 2, "下划不重复判拍")
	_begin("E9")
	_event("press", 1000)
	_event("move", 1040, Vector2(0, -40))
	_event("move", 1080, Vector2(0, 40))
	_tick(1440)
	_check(is_equal_approx(run.height, 80.0) and run.judge.history.size() == 1, "同指不再下划")


func _short_swipes() -> void:
	for mode in [Mode.SKIP, Mode.SCOOTER, Mode.POGO, Mode.SKATES]:
		_begin("半拍连点与微划 %d" % mode, mode)
		for i in 4:
			_dispatch("press", i * 187_500)
			_dispatch("release", i * 187_500 + 25_000)
		_check(not run.airborne and run.judge.history.size() == 4, "160 BPM 半拍不误跳")
		_event("press", 1000)
		_event("move", 1020, Vector2.UP * 15)
		_check(not run.airborne, "上划 15 不起跳")
		_event("release", 1030, Vector2.UP * 16)
		_check(run.airborne and not run.gesture.active and run.vertical_speed < 0, "松手 16 越线")
		_check(run.contacts[-2].kind == "up" and run.contacts[-1].kind == "release"
			and run.contacts[-2].time_us == run.contacts[-1].time_us, "同一松手事件先上划后结束")
		_check(run.judge.history.size() == 5 and run.judge.history[-1].song_us == 1_000_000,
			"松手起跳不改原始按下时刻")
		if mode != Mode.SKATES:
			_do(1100, "up")
			_tick(1749)
			_check(run.airborne and run.vertical_speed > 0, "空中上划不连跳")
			_tick(1750)
			_check(not run.airborne and run.judge.history.size() == 6, "原定时刻落地，空中只记一次")
		_begin("移动和松手同帧", mode)
		_event("press", 500)
		_event("move", 530, Vector2.UP * 16)
		_event("release", 530, Vector2.UP * 16)
		_check(run.airborne and not run.gesture.active and run.judge.score == 100
			and run.contacts.size() == 3, "移动越线加同帧松手仅起跳一次")
		_begin("取消越线", mode)
		_event("press", 500)
		_event("cancel", 540, Vector2.UP * 40)
		_check(not run.airborne and not run.gesture.active and run.judge.score == 100,
			"取消不出招，原始得分不回收")
		for y in [-19, -20, 0, 20]:
			_begin("E19 斜划 %d" % y, mode)
			_event("press", 500)
			_event("release", 530, Vector2(16, y))
			_check(run.airborne == (y == -20) and run.judge.history.size() == 1, "四走法统一方向边界")


func _contacts_and_time() -> void:
	_begin("地面密点")
	_do(405)
	var foot := run.ground.foot
	_do(500)
	_check(run.ground.foot == foot and run.actions.size() == 1 and run.view().age_us == 135_000,
		"95 毫秒密点不重开步态")
	_check(run.judge.history.size() == 2 and run.judge.score == 100 and not run.view().accent,
		"密点可以得分，不改主步重音")
	_check(run.view().soft_us == 40_000 and run.view().soft_accent, "松开后的轻反馈仍取本次密点歌时")
	_do(560)
	_check(run.actions.size() == 2 and run.ground.action == "cross" and run.ground.foot != foot,
		"按上个有效主点计时，密点不无限吞招")
	_check(run.view().soft_us == -1, "主点切换时清除轻反馈")
	for gap in [360, 375, 420, 421]:
		_begin("交叉资格 %d" % gap)
		_do(0)
		_do(375)
		_tick(735)
		_check(run.ground.action == "auto" and run.view().phase == run.ground.foot,
			"交叉满 360 毫秒已回同侧自主步相")
		_do(375 + gap, "up")
		_check(run.view().jump == ("cross" if gap <= 420 else "straight"), "起跳看按下时保存的资格")
	for offset in [Vector2.RIGHT * 16, Vector2.UP * 16, Vector2(20, 16)]:
		for elapsed in [25, 100]:
			_begin("空中错向")
			_do(160, "up")
			_event("press", 500)
			_event("move", 500 + elapsed, offset)
			_event("move", 500 + elapsed, Vector2.DOWN * 32)
			_event("release", 500 + elapsed, Vector2.DOWN * 32)
			_check(run.view().action == "straight" and not run.view().pending and not run.gesture.active,
				"空中错向不能出转身或反向压轮")
			_check(run.judge.score == 100 and run.judge.history.size() == 2, "错操作仍独立计分")
			_do(620)
			_check(run.view().action == "spin" and not run.view().failed, "新指立即恢复招式资格")
	for end in ["cancel", "release"]:
		_begin("空中最后事件 " + end)
		_do(160, "up")
		_event("press", 500)
		_event(end, 600, Vector2.DOWN * 16)
		_check(run.view().action == ("dive" if end == "release" else "straight"),
			"恰好 100 毫秒只在真实松手时压轮")
		_check(run.judge.score == 100 and run.judge.history.size() == 2, "切招不重新计分")
	_begin("轻微手抖")
	_do(160, "up")
	_event("press", 500)
	_event("release", 540, Vector2(-9, -12))
	_check(run.view().action == "spin" and run.judge.score == 100, "轻微手抖仍是点按")


func _late_swipes() -> void:
	for ending in ["move", "release"]:
		for ms in [760, 800, 801]:
			_begin("E18 " + ending + str(ms))
			_do(960, "up")
			_event("press", 1720)
			_event(ending, 1000 + ms, Vector2.DOWN * 16)
			if ending == "move":
				_event("release", 1000 + ms, Vector2.DOWN * 16)
			if ms == 760:
				_check(run.airborne and run.air.action == "dive" and run.air.land_us == 1_800_000,
					"短余量有效下划不延长滞空")
			_tick(1801)
			_check(run.ground.action == ("low" if ms == 760 else "normal") and run.judge.history.size() == 2,
				"触地或之后不能补招")
	_play("A1")
	_do(4400)
	_tick(4480)
	_check(run.ground.action == "arc" and run.judge.history.size() == 3, "E18 极晚按下不覆盖弧滑")
	for vector in [Vector2.RIGHT * 16, Vector2.UP * 16, Vector2.RIGHT * 15]:
		_begin("E15 " + str(vector))
		_do(3640, "up")
		_event("press", 4000)
		_event("move", 4040, vector)
		if vector.length() >= 16:
			_event("move", 4080, Vector2.DOWN * 16)
		_event("release", 4080, vector)
		_check(run.view().action == ("spin" if vector.length() == 15 else "straight"),
			"首个明确错向优先，轻抖除外")
		_check(run.judge.score == 100 and run.judge.history.size() == 2, "错向不回收分数")
	_begin("E16 连续密点")
	for ms in [0, 60, 120, 180, 240]:
		_do(ms)
	_check(run.actions.map(func(item): return item.at_us) == [0, 120_000, 240_000]
		and run.judge.history.size() == 5, "五次判拍，三次主点")
	for ms in [99, 100]:
		_begin("E16 边界")
		_do(0)
		_do(ms)
		_check(run.ground.action == ("cross" if ms == 100 else "push"), "100 毫秒包含在交叉资格内")
	for hold in [false, true]:
		_begin("E16 密点微划或长按")
		_do(0)
		_event("press", 60)
		if hold:
			_tick(280)
			_check(run.ground.action == "crouch" and run.ground.speed == 225, "密点长按不被吞")
		else:
			_event("release", 100, Vector2.UP * 16)
			_check(run.airborne and run.air.action == "straight", "密点上划不被吞")


func _interruptions() -> void:
	_play("D2")
	_tick(4100)
	var before := run.height
	run.interrupt(4_100_000, 130_000_000)
	_check(run.height == before and run.judge.score == 100, "E10 暂停")
	_tick(4199)
	_check(run.airborne, "E10 还需 100ms 触地")
	_tick(4200)
	_check(run.ground.action == "wobble", "E10 续播落地")
	_tick(4680)
	_check(run.ground.action == "auto" and run.judge.score == 100, "E10 失衡计时")
	_begin("E10")
	_event("press", 500)
	_tick(800)
	run.interrupt(800_000, 130_000_000)
	_event("release", 820)
	_do(900, "up")
	_check(run.view().jump == "straight" and run.contacts[1].kind == "cancel", "压低不赠余速")
	_begin("E11", Mode.SKIP)
	_tick(14690)
	run.set_mode(Mode.SKATES)
	_do(14690, "up")
	_check(run.airborne and run.view().jump == "straight", "标记时立刻接管")
	_begin("E11")
	_do(32400, "up")
	_tick(32690)
	run.set_mode(Mode.SCOOTER)
	_do(32760)
	_check(run.mode == Mode.SKATES and run.view().action == "spin", "跳跃跨段")
	_tick(33240)
	_check(run.mode == Mode.SCOOTER and not run.airborne, "接地交接")
	_do(33240)
	_do(33400)
	_check(not run.airborne and run.mode == Mode.SCOOTER, "交接后的双击只跟步")
	_do(33500, "up")
	_check(run.airborne and run.mode == Mode.SCOOTER, "交接后上划起跳")
	_begin("E11")
	_event("press", 1000)
	_tick(1300)
	run.set_mode(Mode.SKATES)
	_check(run.ground.speed == 225, "重复标记不重置")
	run.set_mode(Mode.POGO)
	_event("move", 1310, Vector2(0, -40))
	_event("release", 1320)
	_do(1350)
	_check(not run.airborne and run.judge.history.size() == 2, "旧指不转移")
	for mode in [Mode.SKIP, Mode.SCOOTER, Mode.POGO]:
		_begin("E11", mode)
		_do(500)
		_do(600)
		_check(not run.airborne, "双击只跟步")
		_do(680, "up")
		_check(run.airborne and run.vertical_speed < 0, "小上划起跳")
		run.set_mode(Mode.SKATES)
		_do(1000)
		_check(run.mode == mode and run.judge.score == 100
			and run.judge.history.back().delta == 100, "旧跳保持，两次拍外后空中按下仍判拍")
		_tick(1440)
		_check(run.mode == Mode.SKATES and not run.airborne, "落地采用新走法")
	# 混音停顿期间，外推读数即使正好压在拍上，也只能作为原始诊断数据保存。
	_begin("时钟复位")
	var press: InputEvent
	if touch:
		press = InputEventScreenTouch.new()
	else:
		press = InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.device = 0
	press.position = POINT
	run.input(press, 3_700_000, 4_000_000, 9_000_000, false)
	var original: Dictionary = run.judge.history.back()
	_check(original.song_us == 4_000_000 and original.ticks_us == 9_000_000, "保留异常读数")
	_check(not original.judged and not run.view().accent and run.judge.score == 0, "无重音或误计分")
	_event("move", 3740, Vector2(0, -40))
	_event("release", 3760)
	_check(run.airborne and run.view().jump == "straight", "仍可操作")
	_do(4000)
	_check(run.judge.score == 100 and run.view().action == "spin", "恢复后该拍仍能命中")


func _check_rates() -> int:
	var trials := 0
	for device in [false, true]:
		touch = device
		for variant in ["normal", "silent"]:
			profile = variant
			for name in ROUNDS:
				for shift in [0, 250]:
					var baseline := []
					for hz in [30, 60, 90, 120, 144]:
						sample_hz = hz
						_replay(name, shift)
						var events := [run.contacts, run.actions, run.judge.history, run.judge.score]
						if baseline.is_empty():
							baseline = events.duplicate(true)
						else:
							_check(events == baseline, "%d Hz 的输入、动作与判拍记录应与 30 Hz 一致" % hz)
						trials += 1
	sample_hz = 0
	return trials


func _run() -> void:
	trace = "--trace" in OS.get_cmdline_user_args()
	actor = load("res://demo/xiaopai.tscn").instantiate()
	root.add_child(actor)
	for device in [false, true]:
		touch = device
		for variant in ["normal", "sparse", "skip", "fast", "silent"]:
			profile = variant
			for name in ROUNDS:
				for shift in [0, 250]:
					_replay(name, shift)
		profile = "normal"
		_ground_combos()
		_tricks()
		_inputs()
		_short_swipes()
		_contacts_and_time()
		_late_swipes()
		_interruptions()
	var trials := 160
	if "--rates" in OS.get_cmdline_user_args():
		trace = false
		trials += _check_rates()
	actor.free()
	print("SKATE_REPLAYS=", trials, " CHECKS=", checks, " FAILURES=", failures)
	quit(1 if failures else 0)
