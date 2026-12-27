extends SceneTree

## 核对欢跳步四拍发力、带杆转圈、骑车点头和手势接管。可用 Godot 无头运行。
const Actor := preload("res://demo/xiaopai.gd")
const Session := preload("res://demo/skating/play_session.gd")
const RunActor := preload("res://demo/skating/run_actor.gd")
const SCENE := preload("res://demo/xiaopai.tscn")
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


func _four_beats(actor: Actor, mode: int, fps: int) -> void:
	actor.force_mode(mode)
	actor.advance(0.23)
	var size := actor.scale.x
	var peaks := PackedFloat32Array()
	for stage in range(1, 5):
		actor.tap_step(INF if stage == 1 else 0.375)
		var peak := 0.0
		var previous := 0
		for tick in range(ceili(0.375 * fps) + 1):
			var age := mini(375_000, roundi(tick * 1_000_000.0 / fps))
			var dt := float(age - previous) / 1_000_000
			actor.advance(dt)
			var frame := actor.frame
			var phase := actor._step_phase
			var scale_y := actor.scale.y
			var lean := actor.skew
			actor.show_walk_beat(stage, age)
			var visible_pose := actor.transform
			actor.show_walk_beat(stage, age)
			_check(visible_pose.is_equal_approx(actor.transform), "暂停或同帧刷新不叠加重音")
			_check(actor.frame == frame and actor._step_phase == phase and actor.scale.y == scale_y,
				"重音不改变原步相、帧或按压高度")
			_check(absf(actor.skew - lean) <= dt * 3.1 + 0.00001, "发力与收势保持连续")
			_check(is_zero_approx(actor.to_global(Vector2(55, 0)).y - actor.global_position.y)
				and is_zero_approx(actor.to_global(Vector2(-55, 0)).y - actor.global_position.y),
				"两侧脚底在同一条基线上")
			if age == 0 or age >= Actor.WALK_BEAT_US:
				_check(is_zero_approx(actor.skew) and is_equal_approx(actor.scale.x, size), "起止姿势回到原帧")
			if absf(actor.skew) > absf(peak):
				peak = actor.skew
			previous = age
		peaks.append(peak)
	_check(peaks[0] > 0.05 and peaks[1] < -0.05 and peaks[2] > peaks[0] and peaks[3] < peaks[1],
		"四拍前后交替，第三、四拍加重，走法 %d，帧率 %d" % [mode, fps])


func _interrupt(actor: Actor, mode: int) -> void:
	actor.force_mode(mode)
	var neutral := actor.transform
	actor.show_walk_beat(4, 60_000)
	actor.request_mode(Actor.Mode.SKATES)
	actor.show_walk_beat(4, 70_000)
	_check(actor.transform.is_equal_approx(neutral), "换装清除重音")
	actor.force_mode(mode)
	actor.show_walk_beat(4, 60_000)
	actor.advance(0.0, 0.0)
	actor.show_walk_beat(4, 70_000)
	_check(actor.transform.is_equal_approx(neutral), "跳跃优先于重音")
	actor.force_mode(mode)
	actor.show_walk_beat(4, 60_000)
	actor.force_mode(Actor.Mode.SKATES)
	actor.show_walk_beat(4, 70_000)
	_check(actor.transform.is_equal_approx(neutral), "轮滑不沿用走法重音")


func _advance(view: RunActor, t: int) -> void:
	var dt := float(t - view.session.now_us) / 1_000_000
	view.session.advance_to(t)
	view.present(dt)


func _tap(view: RunActor, t: int, jump := false) -> void:
	var touch := InputEventScreenTouch.new()
	for pressed in [true, false]:
		_advance(view, t)
		touch.position = Vector2(180, 462 if jump and not pressed else 480)
		touch.pressed = pressed
		_check(view.input(touch, t, t, t), "游玩区未收到触屏事件")
		t += 20_000


func _song(view: RunActor, mode: int, bpm: int) -> void:
	var actor := view.player
	var beats := PackedInt64Array()
	for i in 11:
		beats.append(300_000 + roundi(i * 60_000_000.0 / bpm))
	view.session.reset(mode, beats, beats[-1] + 2_000_000)
	actor.force_mode(mode)
	var first := 0.0
	for i in beats.size():
		if i == 5:
			continue
		if i == 8:
			var between := (beats[7] + beats[8]) / 2
			_tap(view, between)
			_advance(view, between + 60_000)
			_check(is_zero_approx(actor.skew), "拍外点按不触发重音")
		# 在命中窗两端交替点按。160 BPM 的最短连续命中间隔为 195 毫秒。
		var t := beats[i] + (90_000 if i % 2 == 0 else -90_000)
		if i == 6:
			t = beats[i]
		_tap(view, t, i == 10)
		if i == 6:
			_tap(view, t + 40_000) # 同拍再按，当前动作应继续，下一拍重新起势。
		_advance(view, t + 60_000)
		if i == 0:
			first = actor.skew
		if i < 4:
			_check(actor.skew * (1.0 if i % 2 == 0 else -1.0) > 0.05, "%d BPM 第 %d 拍整人重音" % [bpm, i + 1])
		elif i in [4, 6, 7, 8]:
			_check(is_equal_approx(first, actor.skew), "四拍循环、漏拍、重复、拍外后从首拍动作开始")
		elif i == 9:
			_check(actor.skew < -0.05, "断拍后仍能继续接第二拍")
		else:
			_check(view.session.airborne and is_zero_approx(actor.skew), "上划立即接跳")
		_advance(view, t + 168_000)
		_check(is_zero_approx(actor.skew), "重音按真实游玩时间结束")
	var judge := view.session.judge
	_check(judge.score == 950 and judge.history.size() == 12 and judge.history[6].accent
		and judge.history[6].delta == 0 and not judge.history[8].accent and judge.history[8].delta == -50,
		"十次踩拍、一次重复、一次拍外独立判定")

	# 从拍外开始连续乱点，期间碰巧得分也不应打断原有的自主步相。
	view.session.reset(mode, beats, beats[-1] + 2_000_000)
	actor.force_mode(mode)
	var gaps := PackedInt64Array([83_000, 63_000, 127_000, 110_000, 94_000, 121_000])
	var at := 110_000
	var count := 0
	while at <= beats[-1] + 90_000:
		_tap(view, at)
		_advance(view, at + 60_000)
		var auto_phase: float = float(at + 60_000) / 1_000_000 / Actor.AUTO_STEP_SECONDS[mode]
		var error := actor._step_phase - auto_phase
		var cycle: int = Actor.STEPS_PER_CYCLE[mode]
		_check(absf(wrapf(error, -0.5 * cycle, 0.5 * cycle)) < 0.0001, "乱点跟随自主步相")
		_check(is_zero_approx(actor.skew) and not view.session.airborne, "乱点不触发重音或跳跃")
		at += gaps[count % gaps.size()]
		count += 1
	# 两种速度都命中 11 个新拍，实际扣分 20 次，其余拍外操作发生在 0 分时。
	_check(judge.score == 100 and judge.history.size() == count, "乱点按原判定窗口计分，逐次扣至最低 0 分")


func _ride_reset(view: RunActor, mode: int, bpm: int) -> PackedInt64Array:
	var beats := PackedInt64Array()
	for i in 9:
		beats.append(300_000 + roundi(i * 60_000_000.0 / bpm))
	view.session.reset(mode, beats, beats[-1] + 2_000_000)
	view.player.force_mode(mode)
	view.present(0.0)
	return beats


func _mouse(view: RunActor, t: int, down: bool) -> void:
	_advance(view, t)
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = Vector2(180, 480)
	event.pressed = down
	_check(view.input(event, t, t, t), "未接收到游玩区鼠标按下或松手")


func _ride_pose(view: RunActor, size: float) -> void:
	var actor := view.player
	var ride: Sprite2D = actor.get_node("Ride")
	var pogo := view.session.mode == Actor.Mode.POGO
	_check(ride.visible and is_zero_approx(actor.self_modulate.a), "跟拍整人图集与自主行进图层互斥")
	_check(is_zero_approx(actor.skew) and actor.scale.is_equal_approx(Vector2.ONE * size),
			"点头或转圈不压扁或剪切整人图集")
	_check(ride.frame >= (0 if pogo else 24) and ride.frame < (24 if pogo else 48), "只选当前走法的动作帧")
	var foot := view.resting_y - (view.session.pogo.height if pogo else 0.0)
	_check(ride.offset.y == Actor.FOOT_OFFSET and is_equal_approx(ride.to_global(Vector2(-55, 0)).y, foot)
			and is_equal_approx(ride.to_global(Vector2(55, 0)).y, foot), "杆底随高度移动，骑车点头时双轮贴地")


func _ride_chain(view: RunActor, mode: int, bpm: int, fps: int) -> void:
	var beats := _ride_reset(view, mode, bpm)
	var actor := view.player
	var size := actor.scale.x
	var ride: Sprite2D = actor.get_node("Ride")
	var pogo := mode == Actor.Mode.POGO
	var seen := {}
	for i in 6:
		# 相邻输入间隔交替比主拍长、短 180 毫秒。每拍都从操作时刻开始反馈。
		var error := -90_000 if i % 2 == 0 else 90_000
		var t := beats[i] + error
		var next := beats[i + 1] - error
		_mouse(view, t, true)
		_ride_pose(view, size)
		_check(actor.get_node("BeatInk").visible and view.session.judge.score == (i + 1) * 100,
				"得分和笔触在命中当帧出现")
		if not pogo:
			_check(ride.frame in [24, 25], "每次命中从抬头前的点头起势开始")
		_mouse(view, t + 20_000, false)
		_ride_pose(view, size)
		var until := next if i < 5 else (view.session.pogo.landing_us if pogo else t + Actor.NOD_US)
		var start := view.session.now_us
		var samples := ceili((until - start) * fps / 1_000_000.0)
		var previous := ride.frame
		for j in range(1, samples + 1):
			var sample := mini(until - 1, start + roundi(j * 1_000_000.0 / fps))
			_advance(view, sample)
			if not pogo and sample >= t + Actor.NOD_US:
				_check(not ride.visible and actor.self_modulate.a == 1.0, "点头完成交回骑车循环")
				continue
			_ride_pose(view, size)
			if pogo:
				_check(view.session.pogo.active and posmod(ride.frame - previous, 24) <= 4,
						"连拍中不落地，转过正面后继续正向转动")
			else:
				_check(ride.frame >= previous, "点头从低头到回弹依次播放")
			seen[ride.frame] = true
			previous = ride.frame
		if i == 5:
			_advance(view, until)
			_check(not ride.visible and actor.self_modulate.a == 1.0 and actor.position.y == view.resting_y,
					"停手后恢复地面整人图层")
			if pogo:
				_check(actor.frame == mode * Actor.MODE_FRAMES, "杆底接地时从自主弹跳的接触帧开始")
			_advance(view, until + 100_000)
			_check(actor.frame > mode * Actor.MODE_FRAMES, "恢复自主行进")
	_check(seen.size() >= 8, "跟拍时确实选过不同的姿态帧")


func _ride_inputs(view: RunActor, mode: int, bpm: int) -> void:
	var beats := _ride_reset(view, mode, bpm)
	var actor := view.player
	var ride: Sprite2D = actor.get_node("Ride")
	var game := view.session
	var t := beats[0]
	var pogo := mode == Actor.Mode.POGO
	_tap(view, t - 150_000)
	_check(not ride.visible, "拍外操作不启动转圈或点头")
	_tap(view, t)
	var deadline := game.pogo.landing_us
	for dt in [40_000, 80_000, 150_000]:
		_tap(view, t + dt)
		_check(ride.visible and game.pogo.landing_us == deadline and (pogo or game.nod_at_us == t),
				"密点、同拍重复和拍外操作不重置当前动作")
	_check(game.judge.history.size() == 5 and game.judge.score == 50, "保留全部原始判拍和扣分")
	var pose := actor.transform
	var frame := ride.frame
	game.interrupt()
	view.present(0.0)
	_check(ride.visible and frame == ride.frame and pose.is_equal_approx(actor.transform), "暂停不跳帧也不重播")
	game.set_mode(Actor.Mode.SKIP)
	view.present(0.0)
	_check(not ride.visible and actor.position.y == view.resting_y, "切换走法清理旧图层和旧高度")

	_ride_reset(view, mode, bpm)
	_mouse(view, t - 250_000, true)
	_check(not ride.visible, "拍外长按起点不出招")
	_mouse(view, t, false)
	_check(ride.visible and actor.get_node("BeatInk").visible and game.judge.history.size() == 2
			and game.judge.history[-1].kind == "release" and game.judge.score == 100, "仅松开踩拍也能独立触发动作")
	_mouse(view, beats[4], true)
	_mouse(view, beats[5], false)
	_check(ride.visible and game.judge.score == 300 and game.judge.history.size() == 4
			and (game.pogo.landing_us > beats[6] if pogo else game.nod_at_us == beats[5]),
			"按下、长按松开各命中新拍，松开时续转或再点头")

	_ride_reset(view, mode, bpm)
	_tap(view, t, true)
	_advance(view, t + 330_000)
	_check(game.airborne and game.judge.history.size() == 1, "跟拍按下不吞同指上划，上划不重复判拍")
	if pogo:
		_check(game.pogo_jump and ride.visible and ride.frame < 24
				and is_equal_approx(actor.position.y, view.resting_y - game.height),
				"跳跳杆在原跳跃高度继续带杆转动")
	else:
		_check(not ride.visible and actor.frame >= Actor.SPIN_START and actor.frame < Actor.SPIN_START + Actor.SPIN_FRAMES,
				"骑车上划立即切到原转身跳")
	_tap(view, beats[1])
	_advance(view, t + 740_000)
	_check(not game.airborne and game.judge.score == 200 and ride.visible == pogo, "空中再点不二次起跳，只有杆继续转动")

	for preview in [false, true]:
		game.reset(mode, PackedInt64Array(), 0)
		game.preview_rides = preview
		actor.force_mode(mode)
		_tap(view, t)
		_check(ride.visible == preview and game.judge.score == 0, "仅预览允许无拍表试动作，仍不计分")
	game.preview_rides = false


func _pogo_takeoff(view: RunActor) -> void:
	# 自主弹跳在约 520 毫秒时杆底已离地。接管时不能先把它放回地面。
	var actor := view.player
	var t := 520_000
	view.session.reset(Actor.Mode.POGO, PackedInt64Array([t, t + 375_000]), 2_000_000)
	actor.force_mode(Actor.Mode.POGO)
	_advance(view, t)
	var tip := actor.pogo_tip_height()
	_check(tip > 10.0, "自主弹跳的顶点应已离地")
	_mouse(view, t, true)
	_check(is_equal_approx(view.resting_y - actor.position.y, tip), "从原有杆底高度接管，不先回落")
	_mouse(view, t + 20_000, false)
	_advance(view, t + 200_000)
	_check(is_equal_approx(view.resting_y - actor.position.y, view.session.pogo.height), "起转后平滑并入同一高度轨迹")
	_advance(view, view.session.pogo.landing_us)
	_check(actor.frame == Actor.Mode.POGO * Actor.MODE_FRAMES and actor.position.y == view.resting_y,
			"长帧直接跨到着地时也从压簧首帧接回")


func _run() -> void:
	for size in [0.47, 1.5]:
		var actor := SCENE.instantiate() as Actor
		actor.scale = Vector2.ONE * size
		root.add_child(actor)
		var view := RunActor.new(Session.new(), actor)
		for fps in [30, 60, 120]:
			_four_beats(actor, Actor.Mode.SKIP, fps)
		_interrupt(actor, Actor.Mode.SKIP)
		for bpm in [90, 160]:
			_song(view, Actor.Mode.SKIP, bpm)
		for mode in [Actor.Mode.SCOOTER, Actor.Mode.POGO]:
			for bpm in [90, 160]:
				for fps in [30, 60, 120]:
					_ride_chain(view, mode, bpm, fps)
				_ride_inputs(view, mode, bpm)
		_pogo_takeoff(view)
		actor.free()
	print("WALK_BEAT_CHECKS=", _checks, " FAILURES=", _failures)
	quit(1 if _failures else 0)
