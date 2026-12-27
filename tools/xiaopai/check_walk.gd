extends SceneTree

## 在项目根目录运行 godot --headless --script res://tools/xiaopai/check_walk.gd。
## 只测输入与步态时，追加 -- --offline，跳过真实曲目的时钟检查。
const Session := preload("res://demo/skating/play_session.gd")
const Xiaopai := preload("res://demo/xiaopai.gd")
const RunActor := preload("res://demo/skating/run_actor.gd")
const DT := 1.0 / 60.0
var _checks := 0
var _failures := 0
var _ticks_us := 0


func _tick(runner: Node) -> void:
	_ticks_us += roundi(DT * 1_000_000)
	runner._physics_process(DT)


func _seek_marker(instance: ChirpEventInstance, seconds: float) -> void:
	# 65 次手动步进发生在同一引擎帧，混音线程可能还在上一段。
	# 固定本局可听位置，只让物理与换装前进，不依赖后台混音的调度时机。
	var latency: float = root.get_node("Chirp").get_output_latency()
	instance.set_paused(false)
	instance.set_timeline_position(seconds + latency)
	instance.set_paused(true)


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error(label)


func _click(rise := 0.0) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = Vector2(195, 350 if down else 350 - rise)
		event.pressed = down
		root.push_input(event, true)


func _check_input() -> void:
	var session := Session.new()
	var steps: Array[float] = []
	session.stepped.connect(func(interval: float): steps.append(interval))
	var touch := InputEventScreenTouch.new()
	var mouse := InputEventMouseButton.new()
	mouse.pressed = true
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.device = InputEvent.DEVICE_ID_EMULATION
	for mode in Xiaopai.STEPS_PER_CYCLE.size():
		session.reset(mode, PackedInt64Array(), 0)
		steps.clear()
		touch.position = Vector2(180, 480)
		touch.pressed = true
		_check(session.input(touch, 0, 0, 0), "轻触立即迈步 %d" % mode)
		_check(not session.input(mouse, 100, 0, 100), "过滤模拟鼠标")
		touch.index = 1
		_check(not session.input(touch, 200, 0, 200), "忽略第二根手指")
		touch.index = 0
		touch.pressed = false
		session.input(touch, 40_000, 0, 40_000)
		touch.pressed = true
		session.input(touch, 151_667, 0, 151_667)
		touch.pressed = false
		session.input(touch, 170_000, 0, 170_000)
		_check(not session.airborne and session.judge.history.size() == 2, "连点只跟步 %d" % mode)
		if mode == Xiaopai.Mode.SKATES:
			_check(session.ground.action == "cross", "轮滑连点交叉")
		else:
			_check(steps == [INF, 0.151667], "保留相邻按下的间隔 %d" % mode)
		touch.pressed = true
		session.input(touch, 300_000, 0, 300_000)
		session.advance_to(620_000)
		_check(not session.airborne and session.judge.history.size() == 3, "按住不重发 %d" % mode)
		touch.pressed = false
		touch.position.y -= 16
		session.input(touch, 640_000, 0, 640_000)
		_check(session.airborne and session.vertical_speed < 0, "松开上划起跳 %d" % mode)
		_check(not session.gesture.active and session.judge.history.size() == 3, "越线不重判 %d" % mode)
		touch.pressed = true
		session.input(touch, 740_000, 0, 740_000)
		touch.pressed = false
		touch.position.y -= 16
		session.input(touch, 780_000, 0, 780_000)
		var landing := 1_640_000 if mode == Xiaopai.Mode.SKATES else 1_360_000
		session.advance_to(landing)
		_check(not session.airborne and session.height == 0.0, "空中上划不连跳 %d" % mode)


func _tap(view: RunActor, event: InputEvent, us: int, hold_us := 0, rise := 0) -> void:
	event.position = Vector2(180, 480)
	event.pressed = true
	view.input(event, us, us, us)
	event.position.y -= rise
	event.pressed = false
	var end := us + hold_us
	view.input(event, end, end, end)


func _stride(actor: Xiaopai) -> Array:
	return [actor.frame, actor._step_phase, actor._last_foot, actor._tap_age, actor._tap_period]


func _check_dense_steps() -> void:
	var session := Session.new()
	var steps: Array[float] = []
	session.stepped.connect(func(interval: float): steps.append(interval))
	var actor := load("res://demo/xiaopai.tscn").instantiate() as Xiaopai
	root.add_child(actor)
	var view := RunActor.new(session, actor)
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	var touch := InputEventScreenTouch.new()
	var beats := PackedInt64Array([0, 60_000, 120_000, 180_000, 240_000])
	for mode in [Xiaopai.Mode.SKIP, Xiaopai.Mode.SCOOTER, Xiaopai.Mode.POGO]:
		for event in [mouse, touch]:
			var label := "%d %s" % [mode, event.get_class()]
			session.reset(mode, beats, 1_000_000)
			actor.force_mode(mode)
			steps.clear()
			for i in beats.size():
				if i > 0:
					view.present(0.06)
				var before := _stride(actor)
				_tap(view, event, beats[i], 40_000)
				if i == 1 or i == 3:
					_check(before == _stride(actor), "密点不重置步相、支撑脚或步频 " + label)
			_check(steps == [INF, 0.12, 0.12], "仅 0、120、240 毫秒落步 " + label)
			_check(session.judge.history.size() == 5 and session.judge.score == 500,
				"五次初按独立判拍 " + label)

			session.reset(mode, beats, 1_000_000)
			steps.clear()
			_tap(view, event, 0)
			_tap(view, touch if event == mouse else mouse, 99_999)
			_check(steps == [INF], "切换输入来源也不提前落步 " + label)
			_tap(view, event, 100_000)
			_tap(view, event, 287_500)
			_check(steps == [INF, 0.1, 0.1875], "100 毫秒边界和半拍均能跟步 " + label)

			session.reset(mode, beats, 1_000_000)
			steps.clear()
			_tap(view, event, 0, 40_000)
			_tap(view, event, 60_000, 260_000, 16)
			_check(steps == [INF] and session.airborne and not session.gesture.active,
				"密点仍可按住上划起跳并松手 " + label)
			_check(session.judge.history.size() == 2 and session.judge.score == 200,
				"密点上划只计本次初按 " + label)
	actor.free()


func _check_gaits() -> void:
	for mode in Xiaopai.STEPS_PER_CYCLE.size():
		var actor := load("res://demo/xiaopai.tscn").instantiate() as Xiaopai
		root.add_child(actor)
		var resting_scale := actor.scale.y
		actor.request_mode(mode)
		for tick in 65:
			actor.advance(DT)
		var initial := actor.frame
		actor.tap_step(INF)
		if mode != Xiaopai.Mode.SKATES:
			_check(initial == actor.frame, "首击保持当前步态 %d" % mode)
			# 第二次落步才得到可靠的间隔。跟上步频后检查整步、半步和交替脚。
			for step in 2:
				for tick in 30:
					actor.advance(DT)
				actor.tap_step(0.5)
		var start := actor.frame
		for tick in 30:
			actor.advance(DT)
		actor.tap_step(0.5)
		var frames_per_step: int = Xiaopai.CYCLE_FRAMES / Xiaopai.STEPS_PER_CYCLE[mode]
		var next := actor.frame
		_check((next - start + 24) % 24 == frames_per_step % 24, "落脚交替 %d" % mode)
		for tick in 15:
			actor.advance(DT)
		_check((actor.frame - next + 24) % 24 == frames_per_step / 2, "半步帧 %d" % mode)
		for tick in 360:
			actor.advance(DT)
		_check(actor.mode == mode and is_equal_approx(actor.scale.y, resting_scale), "停手恢复 %d" % mode)
		var before := actor.frame
		for tick in roundi(60 * Xiaopai.AUTO_STEP_SECONDS[mode] * Xiaopai.STEPS_PER_CYCLE[mode]):
			actor.advance(DT)
		_check(actor.frame == before, "自动步频 %d" % mode)
		actor.free()


func _run() -> void:
	_check_input()
	_check_dense_steps()
	_check_gaits()
	if "--offline" in OS.get_cmdline_user_args():
		print("WALK_OFFLINE_CHECKS=", _checks, " FAILURES=", _failures)
		quit(1 if _failures else 0)
		return
	var screen = load("res://demo/start_screen.tscn").instantiate()
	root.add_child(screen)
	var runner = screen._runner
	runner.song_mode_practice = true
	var actor: Xiaopai = runner.player
	_click()
	_check(actor.frame == 216 and runner.vertical_speed == 0, "准备期间忽略按下")
	runner._start_at_ms = 0
	# 先等 Chirp 的首个可听时间，再用单调时钟模拟同步测试中的物理帧。
	var deadline := Time.get_ticks_msec() + 3000
	while runner.song_us <= 0 and Time.get_ticks_msec() < deadline:
		await physics_frame
	if runner.song_us <= 0:
		push_error("首曲可听歌时未推进")
		quit(1)
		return
	_ticks_us = Time.get_ticks_usec()
	runner.clock_ticks = func(): return _ticks_us
	for tick in 360:
		_tick(runner)
	_check(actor.position.x > 1000 and actor.mode == Xiaopai.Mode.SKIP, "自动前进，时间线未变时保持走法")
	var resting_scale := actor.scale.y
	_click()
	_check(is_equal_approx(actor.scale.y, resting_scale * 0.96) and runner.vertical_speed == 0, "跑道单击跟步")
	_click()
	_check(runner.vertical_speed == 0, "跑道连点不起跳")
	_click(16.0)
	_check(runner.vertical_speed == -runner.jump_speed, "跑道上划起跳")
	var turns := {}
	for tick in 60:
		_tick(runner)
		if actor.frame >= 192 and actor.frame < 216:
			turns[actor.frame] = true
	_check(turns.size() == 24 and actor.position.y == runner.resting_y, "转身一圈后落地")
	var complete_songs := 0
	for path in screen._song_paths:
		var song = root.get_node("Chirp").events.get_event(path)
		runner.pause_run()
		runner.resume_run(song)
		var modes := {}
		for mark in runner.Timeline.new(song).marks:
			if not runner.WALK_MODES.has(mark.marker.name):
				continue
			var expected: int = runner.WALK_MODES[mark.marker.name]
			var previous := actor.mode
			var target: float = mark.time + 0.1
			_seek_marker(runner.music_instance, target)
			var frames := {}
			for tick in 65:
				_tick(runner)
				if actor.frame % 48 in range(24, 40):
					frames[actor.frame] = true
			_check(actor.mode == expected and runner.session.mode == expected
				and runner.song_us == roundi(target * 1_000_000),
				"%s @ %.3f 实际歌时 %.6f，走法 %d" % [path, mark.time, runner.song_us / 1_000_000.0, actor.mode])
			if previous != expected:
				_check(frames.size() == 16, "换装完整 %s @ %.3f" % [path, mark.time])
			modes[expected] = true
			# 每次定位都会重新创建 MP3 播放器，跨过混音和场景回收帧再定位下一段。
			await create_timer(0.05).timeout
		if modes.size() == Xiaopai.STEPS_PER_CYCLE.size():
			complete_songs += 1
		print(path, "  ", song.markers.size(), " markers, ", modes.size(), " modes")
	_check(complete_songs >= 3, "三首内置歌曲都包含四种走法")
	screen.queue_free()
	await process_frame
	await create_timer(0.2).timeout
	print("WALK_CHECKS=", _checks, " FAILURES=", _failures)
	quit(1 if _failures else 0)
