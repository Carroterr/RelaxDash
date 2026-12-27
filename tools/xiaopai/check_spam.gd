extends SceneTree

## 在真实输入前后读取同一时刻的关节，并另按固定帧率检查画面位移。
const Session := preload("res://demo/skating/play_session.gd")
const RunActor := preload("res://demo/skating/run_actor.gd")
const Player := preload("res://demo/xiaopai.gd")
const Pose := preload("res://demo/skating/skate_pose.gd")
const SCENE := preload("res://demo/xiaopai.tscn")
var _game := Session.new()
var _actor: Player
var _run: RunActor
var _pose: Pose
var _checks := 0
var _failures := 0


func _initialize() -> void:
	call_deferred("_test")


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		if _failures <= 10:
			push_error(label)


func _reset(chart := true) -> void:
	var beats := PackedInt64Array()
	if chart:
		for i in 17:
			beats.append(i * 375_000)
	_game.reset(Player.Mode.SKATES, beats, 6_500_000)
	_actor.force_mode(Player.Mode.SKATES)
	_run.present(0.0)
	_pose = _actor.get_node("SkatePose")


func _points() -> PackedVector2Array:
	var rig := _pose.rig
	return PackedVector2Array([rig.head.to_global(Vector2(0, -80)),
		rig.arms[0].tip.global_position, rig.arms[1].tip.global_position,
		rig.legs[0].tip.global_position, rig.legs[1].tip.global_position])


func _advance(t: int) -> void:
	_game.advance_to(t)
	_run.present(0.0)


func _input_at(t: int, down: bool, swipe := 0) -> void:
	_advance(t)
	var before := _points()
	var yaw := _pose.rig._pose[6]
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	event.position = Vector2(180, 370 + swipe)
	_check(_run.input(event, t, t, 15_000_000 + t), "输入被意外丢弃")
	var after := _points()
	for i in before.size():
		_check(before[i].distance_to(after[i]) < 0.01, "%d 微秒，关节 %d 在输入瞬间跳变" % [t, i])
	_check(absf(angle_difference(yaw, _pose.rig._pose[6])) < 0.001, "接招瞬间改变朝向")
	if down:
		_check(_game.judge.history[-1].song_us == t, "动画不能延迟判拍")


func _ground(gap_us: int, fps: int, chart: bool) -> void:
	_reset(chart)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7000
	var events := []
	var t := 303_000
	while t < 4_400_000:
		var gap := rng.randi_range(37_000, 213_000) if gap_us == 0 else gap_us
		events.append([t, true])
		events.append([t + mini(gap - 4000, rng.randi_range(10_000, 77_000)), false])
		t += gap
	var last := _points()
	var steps := 0
	var presses := events.size() / 2
	for frame in range(6 * fps):
		t = roundi(frame * 1_000_000.0 / fps)
		while not events.is_empty() and events[0][0] <= t:
			var event: Array = events.pop_front()
			var started := _pose._cross_start
			_input_at(event[0], event[1])
			if event[1] and _pose._cross_start >= 0:
				if started != _pose._cross_start:
					steps += 1
				else:
					_check(_pose._touch_frame >= 0, "合并的点按应立即在轮旁回应")
		_advance(t)
		var current := _points()
		_check(is_zero_approx(_pose.rig.bottom), "交替承重时轮底接地")
		if fps == 60:
			_check(last[0].distance_to(current[0]) <= 6, "地面头部跳动过大")
			for i in [3, 4]:
				_check(last[i].distance_to(current[i]) <= 10, "换脚或恢复滑行时跳脚")
		last = current
	_check(_game.judge.history.size() == presses, "每次初按只判一次")
	_check(_pose.animation == &"g.auto" and _pose._touch_frame < 0, "停手后不补播密点")
	if chart:
		if gap_us == 100_000:
			var hits := _game.judge.history.filter(func(event): return event.delta > 0)
			var missed := _game.judge.history.filter(func(event): return not event.accent)
			_check(presses == 41 and hits.size() == 11 and missed.size() == 21
				and _game.judge.score == 50, "41 次密点中有 11 个新拍、9 次重复、21 次拍外，净得 50 分")
			_check(_game.actions.size() == 41 and _game.rhythm.step_at == 303_000,
				"41 次落步判定后仍从首次蹬地的交接点自主滑行")
		return
	if gap_us == 100_000:
		_check(_game.actions.size() == 41 and steps == 20, "保留 41 次实际落步，画面蹬地后接 20 个交叉步")
	elif gap_us >= 187_500:
		_check(steps == presses - 1, "正常半拍和整拍不能合并")


func _transfer() -> void:
	for gap in [99_999, 100_000, 167_999, 168_000]:
		_reset(false)
		_input_at(0, true)
		_input_at(15_000, false)
		_input_at(120_000, true)
		_input_at(135_000, false)
		for t in range(150_000, 120_000 + gap, 16_000):
			_advance(t)
		var at: int = 120_000 + gap
		_input_at(at, true)
		_check(_game.actions.size() == (2 if gap < 100_000 else 3), "实际落步仍以 100 毫秒为界")
		_check(_pose._cross_start == (120_000 if gap < 168_000 else at), "换重心以 168 毫秒为界")
		if gap == 100_000:
			for t in range(at + 10_000, at + 220_001, 10_000):
				_advance(t)
			_check(_game.ground.action == "crouch", "合并动画后同指长按仍能加速")
			_input_at(at + 220_000, false, -18)
			_check(_game.air.action == "high", "同指仍可高跳")
		else:
			_input_at(at + 20_000, false, -18)
			_check(_game.air.action == "cross", "短划不等换重心结束")


func _air() -> void:
	_reset()
	# 直跳后 140 毫秒按下，240 毫秒才确认转身。360 毫秒起能接踢腿，此时仍背对镜头。
	for ms in range(0, 1261, 10):
		var t := ms * 1000
		match ms:
			260, 440, 580, 660, 720, 1030:
				_input_at(t, true)
			300:
				_input_at(t, false, -18)
			540, 610, 670, 740, 1070:
				_input_at(t, false)
			_:
				_advance(t)
		if ms == 580:
			_check(_pose.animation.begins_with("w.a.spin."), "提前按下只摆臂")
		if ms == 670:
			_check(_game.air.action == "kick" and not _game.air.failed, "接招资格仍按按下时刻计算")
		if ms == 1100:
			_check(not _game.airborne and _game.ground.action == "spring", "滞空 800 毫秒，按原时刻着地")
	_check(_game.judge.history.size() == 6, "空中每次初按只判一次")


func _test() -> void:
	_actor = SCENE.instantiate()
	_actor.use_skeleton = true
	_actor.scale = Vector2.ONE * 0.47
	root.add_child(_actor)
	_run = RunActor.new(_game, _actor)
	for fps in [30, 60, 120]:
		for gap in [0, 100_000, 135_000, 187_500, 375_000]:
			_ground(gap, fps, false)
			_ground(gap, fps, true)
	_transfer()
	_air()
	_actor.free()
	print("SKATE_SPAM_CHECKS=", _checks, " FAILURES=", _failures)
	quit(1 if _failures else 0)
