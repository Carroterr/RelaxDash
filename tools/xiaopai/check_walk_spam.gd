extends SceneTree

## 用实际输入和物理步进复现半空乱点。运行 godot --headless --audio-driver Dummy --script res://tools/xiaopai/check_walk_spam.gd。
const Actor := preload("res://demo/xiaopai.gd")
const Session := preload("res://demo/skating/play_session.gd")
const RunActor := preload("res://demo/skating/run_actor.gd")
const HALF_BEAT_US := 187_500
var _checks := 0
var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		if _failures <= 10:
			push_error(label)


func _spam(mode: int, fps: int) -> void:
	var label := "走法 %d，%d FPS，" % [mode, fps]
	var actor := load("res://demo/xiaopai.tscn").instantiate() as Actor
	root.add_child(actor)
	actor.force_mode(mode)
	# 刻意从弹簧或脚已离地的位置按下，不让首帧恰好为落地帧。
	actor.advance(0.68 * Actor.AUTO_STEP_SECONDS[mode])
	var session := Session.new()
	var view := RunActor.new(session, actor)
	var times := PackedInt64Array([0, 22_000, 57_000, 99_999, 100_000, 131_000, 212_000,
		253_000, 317_000, 351_000, 398_000, 457_000, 608_000, 619_000, 983_000, 999_000])
	var regular := times.size()
	for i in 14:
		times.append(1_100_000 + i * HALF_BEAT_US)
	session.reset(mode, times, times[-1] + 3_000_000)
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.position = Vector2(180, 480)
	var steps: Array[float] = []
	session.stepped.connect(func(interval: float): steps.append(interval))
	var cycle: int = Actor.STEPS_PER_CYCLE[mode]
	var now := 0
	var last_step := -1
	var last_phase := 0.0
	for i in times.size():
		# 最后一个物理步切到精确输入时刻，避免把 187.5 毫秒取整成整数帧。
		while now < times[i]:
			var end := mini(times[i], now + roundi(1_000_000.0 / fps))
			var dt := (end - now) / 1_000_000.0
			var phase := actor._step_phase
			var scale_y := actor.scale.y
			session.advance_to(end)
			view.present(dt)
			var stride := fposmod(actor._step_phase - phase, cycle)
			_check(stride > 0 and stride <= dt / 0.1875 + 0.000001, label + "步相只随时间向前推进")
			_check(absf(scale_y - actor.scale.y) <= dt * 0.4 + 0.000001, label + "压低与回弹连续")
			now = end
		var phase_at_press := actor._step_phase
		var frame_at_press := actor.frame
		var scale_at_press := actor.scale.y
		var count := steps.size()
		for down in [true, false]:
			mouse.pressed = down
			view.input(mouse, now, now, now)
			_check(actor.frame == frame_at_press and actor._step_phase == phase_at_press, label + "输入不传送到落地帧")
		if i > 0:
			_check(scale_at_press == actor.scale.y, label + "连点不瞬间重压")
		var accepted := last_step < 0 or now - last_step >= 100_000
		_check(steps.size() == count + int(accepted), label + "保留实际落步间隔")
		if accepted:
			last_step = now
		if i >= regular + 2:
			_check(is_equal_approx(steps[-1], 0.1875), label + "半拍输入仍独立跟步")
			_check(is_equal_approx(actor._step_phase, fposmod(last_phase + 1.0, cycle)), label + "稳定半拍前进完整一步")
		last_phase = phase_at_press
	_check(session.judge.score == 100 * times.size() and session.judge.history.size() == times.size(),
		label + "每次初按独立判拍")
	_check(not session.airborne, label + "连点不触发额外跳跃")
	for tick in 2 * fps:
		session.advance_to(now + roundi((tick + 1) * 1_000_000.0 / fps))
		view.present(1.0 / fps)
	_check(not session.pogo.active and not actor.get_node("Ride").visible and actor.position.y == view.resting_y,
		label + "密点结束后转圈与点头都已结束，恢复正常高度")
	_check(is_equal_approx(actor._walk_rate, 1.0 / Actor.AUTO_STEP_SECONDS[mode])
		and is_equal_approx(actor.scale.y, 1.0), label + "停手后恢复，不补播输入")
	actor.free()


func _run() -> void:
	for mode in [Actor.Mode.SKIP, Actor.Mode.SCOOTER, Actor.Mode.POGO]:
		for fps in [30, 60, 120]:
			_spam(mode, fps)
	print("WALK_SPAM_CHECKS=", _checks, " FAILURES=", _failures)
	quit(1 if _failures else 0)
