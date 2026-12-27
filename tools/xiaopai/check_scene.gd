extends SceneTree

## 在项目根目录运行 godot --headless --audio-driver Dummy --script res://tools/xiaopai/check_scene.gd。
## 全部按钮、手势都从视口进入。只有物理时刻与歌曲定位在边界检查中由测试指定。
const Mode := preload("res://demo/xiaopai.gd").Mode
const DT := 1.0 / 60.0
const POINT := Vector2(180, 480)
const PAUSE := Vector2(47, 51)

var screen
var runner
var ticks := 0
var checks := 0
var failures := 0
var results := 0


# 排在跑道的 _input 之后、GUI 和 _unhandled_input 之前，仅用于 E17 的受控定位。
class DispatchDelay extends Node:
	var once: Callable

	func _input(event: InputEvent) -> void:
		if once.is_valid() and (event is InputEventMouseButton or event is InputEventScreenTouch) and event.pressed:
			var shift := once
			once = Callable()
			shift.call()


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, detail: String) -> void:
	checks += 1
	if not ok:
		push_error(detail)
		failures += 1


func _button(down: bool, point := POINT, touch := false, finger := 0, device := 0) -> void:
	var event: InputEvent
	if touch:
		var tap := InputEventScreenTouch.new()
		tap.index = finger
		event = tap
	else:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		event = click
	event.device = device
	event.position = point
	event.pressed = down
	root.push_input(event, true)


func _click(point := POINT, touch := false) -> void:
	_button(true, point, touch)
	_button(false, point, touch)


func _drag(point: Vector2, touch: bool) -> void:
	var event: InputEvent
	if touch:
		event = InputEventScreenDrag.new()
	else:
		var motion := InputEventMouseMotion.new()
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		motion.relative = point - POINT
		motion.global_position = point
		event = motion
	event.position = point
	event.device = 0
	root.push_input(event, true)


func _seek(ms: int) -> void:
	# 暂停插值，直接用 Chirp 的定位接口把可听歌时对准边界。
	runner.music_instance.set_paused(false)
	var latency: float = root.get_node("Chirp").get_output_latency()
	runner.music_instance.set_timeline_position(ms / 1000.0 + latency)
	runner.music_instance.set_paused(true)


func _at(ms: int) -> void:
	ticks = runner._origin_us + ms * 1000


func _gesture(ms: int, dy: int, touch: bool) -> void:
	_at(ms)
	_button(true, POINT, touch)
	if dy:
		_at(ms + 40)
		_drag(POINT + Vector2(0, dy), touch)
	_at(ms + (60 if dy else 40))
	_button(false, POINT + Vector2(0, dy), touch)


func _legacy() -> void:
	for segment in [[2000, Mode.SKIP], [35200, Mode.SCOOTER], [43200, Mode.POGO]]:
		var ms: int = segment[0]
		var mode: int = segment[1]
		_seek(ms)
		_gesture(ms, 0, false)
		_check(runner.session.mode == mode and runner.player.mode == mode, "走法 %d 可接管" % mode)
		_gesture(ms + 150, 0, false)
		_check(not runner.session.airborne, "走法 %d 密点不误跳" % mode)
		_gesture(ms + 250, -16, mode != Mode.SCOOTER)
		_check(runner.session.airborne and runner.vertical_speed < 0, "走法 %d 上划跳" % mode)
		_at(ms + 1010)
		runner._physics_process(DT)
		_check(runner.player.position.y == runner.resting_y, "走法 %d 触地" % mode)
		await create_timer(0.05).timeout


func _pointers() -> void:
	_seek(15_073)
	_at(46_000)
	var before: int = runner.session.judge.history.size()
	_button(true, POINT, true)
	_button(true, POINT, true, 1)
	_button(false, POINT, true, 1)
	_button(true, POINT, false, 0, InputEvent.DEVICE_ID_EMULATION)
	_button(false, POINT, false, 0, InputEvent.DEVICE_ID_EMULATION)
	_check(runner.session.gesture.active and runner.session.gesture.source == "touch", "E8 原指不被抢占")
	_button(false, POINT, true)
	_click(POINT, true)
	var history: Array = runner.session.judge.history
	_check(history.size() == before + 2 and history[-2].delta == 100, "E8 忽略额外触点与模拟鼠标")
	_check(history[-1].accent and history[-1].delta == 0, "E8 同一主拍只发一次分")
	await create_timer(0.05).timeout


func _sections(touch: bool) -> void:
	var base := 50_000 if not touch else 90_000
	_seek(14_500)
	_at(base)
	runner._physics_process(DT)
	_check(runner.session.mode == Mode.SKIP, "E11 提前换装不提前换规则")
	_button(true, POINT, touch)
	_seek(14_690)
	_at(base + 190)
	_drag(POINT + Vector2.UP * 40, touch)
	_button(false, PAUSE, touch)
	_check(runner.session.mode == Mode.SKATES and not runner.session.airborne, "E11 旧指不转移")
	_check(not runner.session.gesture.active and not screen._song_panel_open, "按钮上方松开原指")
	_gesture(base + 190, -40, touch)
	_check(runner.session.airborne and runner.session.view().jump == "straight", "E11 标记时上划")
	_check(runner.session.judge.history.back().song_us == 14_690_000, "E11 输入时可听歌时")
	_at(base + 1100)
	runner._physics_process(DT)
	await create_timer(0.05).timeout

	_seek(32_400)
	_gesture(base + 17_900, -40, touch)
	_seek(32_760)
	_gesture(base + 18_260, 0, touch)
	_check(runner.session.mode == Mode.SKATES and runner.session.view().action == "spin", "E11 跨段转身")
	_at(base + 18_740)
	runner._physics_process(DT)
	_check(runner.session.mode == Mode.SCOOTER and not runner.player.changing(), "E11 接地换装")
	_gesture(base + 18_740, 0, touch)
	_gesture(base + 18_900, 0, touch)
	_check(not runner.session.airborne and runner.session.mode == Mode.SCOOTER, "E11 代步车双击只跟步")
	_at(base + 19_000)
	_button(true, POINT, touch)
	_at(base + 19_040)
	_button(false, POINT + Vector2.UP * 16, touch)
	_check(runner.session.airborne and not runner.session.gesture.active, "E11 最后松手上划越线")
	_at(base + 19_900)
	runner._physics_process(DT)
	await create_timer(0.05).timeout


func _pause_and_switch() -> void:
	# D2 的动作相对时间不变。实际歌曲对准第一段轮滑中的 18.823 s 主拍。
	runner.music_instance.set_paused(false)
	runner.music_instance.set_timeline_position(18.50)
	await create_timer(0.15).timeout
	_seek(18_503)
	_gesture(123_680, -40, true)
	_seek(18_683)
	_gesture(123_860, 0, true)
	_seek(18_823)
	_gesture(124_000, 40, true)
	_check(runner.session.judge.history.back().delta == 100, "E10 下划按下独立命中")
	_at(124_100)
	_click(PAUSE)
	var run = runner.session
	var score: int = run.judge.score
	var count: int = run.judge.history.size()
	var height: float = run.height
	_check(screen._song_panel_open and runner.music_instance.get_paused(), "E10 暂停打开歌单")
	_check(run.view().action == "dive" and run.view().failed, "E10 失衡下降中")
	await create_timer(0.32).timeout
	_click(screen._song_panel.current.get_global_rect().get_center())
	_check(screen._menu_music_instance != null, "E10 启动独立试听")
	ticks += 5_000_000
	await create_timer(5.0).timeout
	_check(run.height == height and run.now_us == 124_100_000, "E10 试听五秒，动作冻结")
	_check(run.judge.score == score and run.judge.history.size() == count, "E10 试听与暂停不计分")
	_click(PAUSE)
	await create_timer(0.45).timeout
	_check(runner.is_physics_processing() and screen._menu_music_instance == null, "E10 试听淡出后恢复")
	_check(runner.song_us > 18_400_000 and runner.song_us < 20_000_000, "E10 续播仍在原乐段")
	ticks += 99_999
	runner._physics_process(DT)
	_check(run.airborne and run.height > 0, "E10 尚余 1 微秒")
	ticks += 1
	runner._physics_process(DT)
	_check(not run.airborne and run.ground.action == "wobble", "E10 暂停后正好 100ms 接地")
	ticks += 480_000
	runner._physics_process(DT)
	_check(run.ground.action == "auto" and run.judge.score == score, "E10 失衡满 480ms 回正")
	_seek(18_823)
	_click(POINT, true)
	_check(run.judge.history.back().accent and run.judge.history.back().delta == 0
		and run.judge.score == score, "E10 续播后同一主拍不重复给分")
	_button(true)
	ticks += 220_000
	runner._physics_process(DT)
	_check(run.ground.speed == 225.0, "E10 按住压低")
	screen.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	screen.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_check(screen._song_panel_open and not runner.is_physics_processing(), "E10 切后台后保持暂停")
	_check(not run.gesture.active and run.ground.speed == 180.0, "E10 取消压低不赠余速")
	_button(false)
	await create_timer(0.32).timeout
	var old_music = runner.music_instance
	_click(screen._song_panel.get_node("%NextSong").get_global_rect().get_center())
	_check(screen._selected_song_index == 1, "E10 暂停选到下一首")
	runner.clock_ticks = Time.get_ticks_usec
	_click(PAUSE)
	await create_timer(0.7).timeout
	_check(runner.music_instance != old_music and not old_music.is_playing(), "E10 换曲关闭原曲")
	_check(runner.song_us < 1_000_000 and runner.session.mode == Mode.SKIP, "E10 从曲头开始")
	_check(not run.airborne and run.judge.score == 0 and run.judge.history.is_empty(), "E10 换曲清零")


func _wait_for_end() -> void:
	# 等可听尾音播放完毕和结算界面布局更新。曲终是否仍在空中由调用方单独检查。
	var deadline := Time.get_ticks_msec() + 1500
	while not runner.ended and Time.get_ticks_msec() < deadline:
		await physics_frame
	await process_frame


func _results() -> void:
	runner.finished.connect(func(_score: int): results += 1)
	runner.music_instance.set_timeline_position(runner.duration_us * 0.000001 - 0.13)
	await _wait_for_end()
	_check(runner.ended and screen._result.visible and screen._total.text == "0", "零操作结算")
	_click(POINT, true)
	_click(PAUSE)
	_check(runner.session.judge.history.is_empty(), "结算后关闭输入")
	_check(results == 1 and not screen._song_panel_open, "曲终只结算一次")
	var old_id: int = runner.get_instance_id()
	var again: Vector2 = screen._again.get_global_rect().get_center()
	_click(again)
	_click(again)
	await create_timer(0.76).timeout
	runner = screen._runner
	_check(runner.get_instance_id() != old_id and not screen._transition.visible, "重玩防重入")
	# 过场由渲染帧结束，音频实例在接下来的物理帧启动。确认就绪后再测试首个输入。
	var deadline := Time.get_ticks_msec() + 1500
	while runner.music_instance == null or runner.song_us == 0:
		if Time.get_ticks_msec() >= deadline:
			_check(false, "重玩后音乐未启动")
			return
		await physics_frame
	_check(not runner.ended and runner.session.judge.score == 0 and runner.song_us < 1_000_000, "重玩新局")
	_seek(22_668)
	_click(POINT, true)
	_check(runner.session.judge.score == 100, "新曲主拍重新得分")
	runner.music_instance.set_paused(false)
	runner.music_instance.set_timeline_position(runner.duration_us * 0.000001 - 0.22)
	await create_timer(0.06).timeout
	_button(true)
	_drag(POINT + Vector2.UP * 16, false)
	_button(false, POINT + Vector2.UP * 16)
	_check(runner.session.airborne, "曲终前仍可起跳")
	await _wait_for_end()
	_check(runner.ended and runner.session.airborne and screen._total.text == str(runner.session.judge.score),
		"不等跳完即结算")
	_click(screen._back.get_global_rect().get_center())
	_check(screen._runner == null and screen._play_button.is_visible_in_tree(), "结算返回首页")


func _preview() -> void:
	var preview = load("res://demo/xiaopai_preview.tscn").instantiate()
	root.add_child(preview)
	await process_frame
	_check(preview.session.mode == Mode.SKATES, "预览默认轮滑")
	# 等首轮容器排版完成，逐个从视口点击，切换时既不重播也不写入一次手势。
	await process_frame
	var pose = preview.player.get_node("SkatePose")
	for style in [1, 2, 0]:
		var button = preview.get_node("Renderers").get_child(style)
		_click(button.get_global_rect().get_center(), style == 1)
		_check(preview._style == style and preview._guides.visible == (style == 1)
			and pose.has_art() and pose.rig.visible == (style != 2)
			and preview.session.judge.history.is_empty(), "切换轮滑画法 %d" % style)
	for touch in [true, false]:
		_button(true, POINT, touch)
		_drag(POINT + Vector2.UP * 40, touch)
		_button(false, POINT + Vector2.UP * 40, touch)
		_check(preview.session.airborne, "预览上划")
		_click(POINT, touch)
		_check(preview.session.view().action == ("spin" if touch else "scissors"), "预览转身接剪刀换脚")
		_check(not preview.session.judge.history.back().judged and preview.session.judge.score == 0, "静音未判拍")
		preview._origin_us -= 1_100_000
		preview._physics_process(DT)
	_click(preview.modes.get_child(0).get_global_rect().get_center())
	_check(preview.session.mode == Mode.SKIP and preview.session.judge.history.size() == 4, "走法按钮不计分")
	_click(POINT)
	_check(preview.player.get_node("WalkBeat").is_visible_in_tree(), "静音预览可直接试步行跟拍")
	_click(preview.modes.get_child(Mode.BALLOON).get_global_rect().get_center())
	preview._origin_us -= 4_000_000
	preview._physics_process(DT)
	_click(POINT, true)
	_check(preview.session.mode == Mode.BALLOON and preview.player.get_node("Balloon/Beat").is_visible_in_tree()
			and preview.session.judge.score == 0, "气球按钮可进入静音连拍预览，不计分")
	_click(preview.modes.get_child(Mode.SKIP).get_global_rect().get_center())
	preview._physics_process(DT)
	_check(preview.session.mode == Mode.SKIP and not preview.player.get_node("Balloon").visible
			and preview.player.position.y == preview._actor.resting_y, "返回步行预览后双脚归位")
	preview.queue_free()
	await process_frame


func _direct_start() -> void:
	var quick = load("res://demo/start_screen.tscn").instantiate()
	root.add_child(quick)
	var lane = quick._runner
	lane.start_on_skates = true
	lane._start_at_ms = 0
	await create_timer(0.35).timeout
	_check(lane.session.mode == Mode.SKATES and lane.song_us >= 14_690_000, "首曲直达轮滑段")
	_button(true, POINT)
	_drag(POINT + Vector2.UP * 40, false)
	_button(false)
	_check(lane.session.airborne and lane.session.judge.history.size() == 1, "直达轮滑接受上划")
	runner = lane
	runner.clock_ticks = func(): return ticks
	var grid := runner.SongBeats.for_event(runner.music_event) as PackedInt64Array
	for touch in [false, true]:
		for jump in [false, true]:
			runner.session.reset(Mode.SKATES, grid, runner.duration_us)
			runner.player.force_mode(Mode.SKATES)
			var steps := []
			for i in 4:
				var ms := 15_073 + 375 * i
				_seek(ms)
				_gesture(1000 + 375 * i, -16 if jump and i == 2 else 0, touch)
				steps.append(runner.session.view().action)
				if not jump:
					var pose = runner.player.get_node("SkatePose")
					var move: String = ["push", "cross", "sweep", "flourish"][i]
					_check(pose.animation.begins_with("g." + move + ".") and pose.texture != null
						and runner.player.get_node("BeatInk").visible, "E13 地面连拍画面 " + move)
			var expected := ["push", "cross", "cross", "cross"]
			if jump:
				expected = ["push", "cross", "cross", "scissors"]
				var last: Dictionary = runner.session.actions.back()
				_check(last.get("remaining_us") == 465_000 and last.get("success", false),
					"E13 上划后剩余 465 毫秒剪刀换脚")
			_check(steps == expected, "E13 连续四拍 " + str(steps))
			_check(runner.session.judge.history.size() == 4 and runner.session.judge.score == 400,
				"E13 真实首曲连续四次初按 400 分")
	quick.queue_free()
	await process_frame


func _dispatch_time(delay: DispatchDelay) -> void:
	# 歌时和单调时钟同时推进 140 毫秒。另由 check_clock 实测线程阻塞。
	for touch in [false, true]:
		for received in [4000, 3860]:
			runner.session.reset(Mode.SKIP, PackedInt64Array([4_000_000]), runner.duration_us)
			_seek(received)
			_at(750)
			var initial_ticks := ticks
			delay.once = func():
				_seek(received + 140)
				# 恢复后的首次输入可能重建游玩时钟原点，延迟必须从收到按下时计算。
				ticks = initial_ticks + 140_000
			_click(POINT, touch)
			var history: Array = runner.session.judge.history
			_check(not delay.once.is_valid() and history.size() == 1, "E17 延迟期间只判一次")
			if history.size() == 1:
				var hit: Dictionary = history[0]
				_check(hit.ticks_us == initial_ticks and hit.song_us == received * 1000
					and hit.error_us == (received - 4000) * 1000, "E17 界面分发不篡改接收时刻")
				_check(hit.delta == (100 if received == 4000 else 0), "E17 不漏判或补判")
	runner.session.reset(Mode.SKIP, runner.SongBeats.for_event(runner.music_event), runner.duration_us)


func _run() -> void:
	var delay := DispatchDelay.new()
	root.add_child(delay)
	screen = load("res://demo/start_screen.tscn").instantiate()
	root.add_child(screen)
	runner = screen._runner
	runner.song_mode_practice = true
	_click(POINT, true)
	_check(runner.session.judge.history.is_empty(), "未开播不计分")
	runner._start_at_ms = 0
	# 首帧可能包含场景装载的耗时。混音器按真实时间推进，从开始等待起计满同样的 350 毫秒。
	var deadline := Time.get_ticks_msec() + 350
	while runner.song_us == 0 and Time.get_ticks_msec() < deadline:
		await process_frame
	_check(runner.song_us > 0 and runner.session.judge.history.is_empty(), "默认首曲已发声")
	_click(PAUSE, true)
	_check(runner.session.judge.history.is_empty(), "触摸暂停按钮不计分")
	_check(screen._song_panel_open, "触摸能打开暂停页")
	if screen._song_panel_open:
		_click(PAUSE)
		await create_timer(0.1).timeout
	runner.clock_ticks = func(): return ticks
	_dispatch_time(delay)
	delay.queue_free()
	await _legacy()
	await _pointers()
	await _sections(false)
	await _sections(true)
	await _pause_and_switch()
	await _results()
	screen.queue_free()
	await process_frame
	await _preview()
	await _direct_start()
	await create_timer(0.18).timeout
	print("SCENE_CHECKS=", checks, " FAILURES=", failures)
	quit(1 if failures or checks < 100 else 0)
