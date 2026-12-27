extends SceneTree

## godot --headless --audio-driver Dummy --max-fps 60 --script res://tools/xiaopai/check_clock.gd
## 只在 Dummy 驱动中短时阻塞混音，复现主线程和声音一起停顿的情况。
const Mode := preload("res://demo/xiaopai.gd").Mode
const POINT := Vector2(180, 480)
const PAUSE := Vector2(47, 51)
var lane
var checks := 0
var failures := 0


## 先于跑道加入根节点，输入回调顺序在跑道 _input 和 _unhandled_input 之间。
class InputDelay extends Node:
	var armed := false
	var ticks := 0

	func _input(event: InputEvent) -> void:
		if armed and event is InputEventMouseButton and event.pressed:
			armed = false
			ticks = Time.get_ticks_usec()
			OS.delay_msec(140)


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, detail: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(detail)


func _click(point := POINT) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		root.push_input(event, true)


func _touch(down: bool, point := POINT) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.index = 3
	event.pressed = down
	event.position = point
	return event


func _press_sampling(delay: InputDelay) -> void:
	var judge = lane.session.judge
	_check(not Input.use_accumulated_input, "游玩中直接分发输入")
	await _move_to(15_073_000)
	var received := Time.get_ticks_usec()
	var song := roundi(lane.music_instance.get_audible_position() * 1_000_000)
	delay.armed = true
	_click()
	_check(judge.history.size() == 1 and not delay.armed, "分发延时中初按不丢失")
	if not judge.history.is_empty():
		var press: Dictionary = judge.history[0]
		_check(press.ticks_us >= received and press.ticks_us <= delay.ticks, "在 GUI 前取原始时间")
		_check(absi(press.song_us - song) < 10_000 and press.delta == 100, "分发晚 140ms 不改变歌时和分数")
		print("CLOCK initial input difference=", press.song_us - song, "us delta=", press.delta)
	# 让 Chirp 先更新上一长帧的外推起点，避免把已等待的 140ms 加到新定位。
	await create_timer(0.2).timeout

	# 模拟路径必须走 Input 的缓存队列，直接 push_input 无法复现帧末积压。
	await _move_to(16_538_000)
	var before: int = judge.history.size()
	for i in 2:
		Input.parse_input_event(_touch(true))
		Input.parse_input_event(_touch(false))
		_check(judge.history.size() == before + i + 1, "触摸初按不积压到帧末")
		OS.delay_msec(70)
	Input.flush_buffered_events()
	_check(judge.history.size() == before + 2, "刷新队列不二次派发")
	if judge.history.size() == before + 2:
		var first: Dictionary = judge.history[-2]
		var next: Dictionary = judge.history[-1]
		_check(next.ticks_us - first.ticks_us >= 60_000 and next.song_us - first.song_us >= 60_000,
				"同帧两次按下保留实际间隔")
		_check(first.delta == 100 and next.accent and next.delta == 0, "同一拍只加一次")
		print("CLOCK queued interval=", next.song_us - first.song_us, "us")
	await create_timer(0.2).timeout

	# 空中错向与取消都只能撤掉招式意图，不能撤分或在松手时另判一次。
	await _move_to(18_620_000)
	root.push_input(_touch(true), true)
	root.push_input(_touch(false, POINT + Vector2.UP * 40), true)
	var deadline := Time.get_ticks_msec() + 1200
	while lane.song_us < 18_800_000 and not lane.ended and Time.get_ticks_msec() < deadline:
		await physics_frame
	before = judge.history.size()
	root.push_input(_touch(true), true)
	root.push_input(_touch(false, POINT + Vector2.RIGHT * 40), true)
	_check(lane.session.airborne and lane.session.contacts[-2].kind == "reject", "空中明确横划取消意图")
	_check(judge.history.size() == before + 1 and judge.history.back().delta == 100, "错向仍按初按得分")
	var total: int = judge.score
	await create_timer(0.85).timeout
	_check(judge.history.size() == before + 1 and judge.score == total, "触地和画面接续不补判")


func _identity_and_pause(original: bool) -> void:
	var judge = lane.session.judge
	var count: int = judge.history.size()
	var event := _touch(true)
	lane._input(event)
	lane._unhandled_input(_touch(true))
	event.index += 1
	lane._unhandled_input(event)
	event.index -= 1
	_check(judge.history.size() == count, "不同事件或指针不能冒领初按")
	var cancel := _touch(false)
	cancel.canceled = true
	lane._input(cancel)
	lane._unhandled_input(event)
	_check(judge.history.size() == count, "取消后不再接管旧样本")
	# 处理初按前若物理已推进，不能倒退物理时间或把新时刻写入判分记录。
	lane._input(event)
	var raw: int = lane.raw_song_us
	var saved_ticks: int = lane.session.now_us + lane._origin_us
	lane.session.advance_to(lane.session.now_us + 10_000)
	var advanced: int = lane.session.now_us
	lane._unhandled_input(event)
	lane._unhandled_input(event)
	root.push_input(cancel, true)
	count += 1
	_check(judge.history.size() == count and not lane.session.gesture.active, "重复派发和按后取消不重复判拍")
	_check(lane.session.now_us >= advanced and judge.history.back().song_us == raw
			and judge.history.back().ticks_us == saved_ticks, "物理只前进，判拍仍用初按")
	_click(PAUSE)
	_check(not lane.is_physics_processing() and Input.use_accumulated_input == original, "暂停还原积压设置")
	_click(Vector2(300, 200))
	_click(PAUSE)
	await create_timer(0.22).timeout
	_check(lane.is_physics_processing() and not Input.use_accumulated_input, "恢复后直接接收输入")
	_check(judge.history.size() == count and lane._press_samples.is_empty(), "暂停、遮罩和继续均不留初按")
	lane._input(event)
	lane.pause_run()
	lane.resume_run(lane.music_event)
	lane._unhandled_input(event)
	_check(judge.history.size() == count, "暂停期间的旧样本在续播后失效")
	await create_timer(0.25).timeout


func _switch_song(screen: Control, original: bool) -> void:
	var old_song: ChirpEvent = lane.music_event
	var next_song: ChirpEvent = root.get_node("Chirp").events.get_event(screen._song_paths[1])
	var first := _touch(true)
	lane._input(first)
	lane.pause_run()
	Input.use_accumulated_input = false
	lane.resume_run(next_song)
	lane._unhandled_input(first)
	_click()
	_check(lane.session.judge.history.is_empty() and lane.session.judge.score == 0, "切歌不继承旧输入，未出声不占拍")
	await create_timer(0.35).timeout
	await _move_to(2_001_000)
	_click()
	_check(lane.session.judge.score == 100 and lane.session.judge.history.back().beat_us == 2_001_000,
			"切歌后按新曲 90 BPM 计分")
	lane.pause_run()
	_check(not Input.use_accumulated_input, "暂停保留进入游玩前已关闭的积压开关")
	Input.use_accumulated_input = original
	lane.resume_run(old_song)
	await create_timer(0.35).timeout
	_check(lane.session.judge.history.is_empty() and lane.session.judge.score == 0, "切回原曲从零开始")


func _short_stall() -> void:
	# 恢复一次混音后再进入 Chirp 更新，复现只有 _clock_nudge 的短暂失同步。
	await _move_to(20_113_000)
	await process_frame
	_stall(185)
	OS.delay_msec(15)
	await process_frame
	var stream: ChirpEventInstance = lane.music_instance
	var player: AudioStreamPlayer = stream._voices[0].player
	var mixed := player.get_playback_position() + AudioServer.get_time_since_last_mix()
	var lead := stream.get_timeline_position() - mixed
	var raw := roundi(stream.get_audible_position() * 1_000_000)
	_click()
	var captured: Dictionary = lane.session.judge.history.back()
	print("CLOCK correction lead=", lead, " nudge=", stream._clock_nudge, " judged=", captured.judged)
	_check(lead > stream.RESYNC_TOLERANCE and stream._clock_doubt == 0, "复现短暂停顿后的渐进校时")
	_check(absi(captured.song_us - raw) < 10_000 and not captured.judged and captured.delta == 0,
			"缓慢纠偏时保留原始歌时，不提前占拍")
	await create_timer(0.55).timeout
	_click()
	_check(lane.session.judge.history.back().judged and not captured.judged, "校时后不补判停顿期输入")


func _stall(ms: int) -> void:
	AudioServer.lock()
	OS.delay_msec(ms)
	AudioServer.unlock()


func _move_to(target_us: int) -> void:
	# 提前定位，给 MP3 新语音和校时留出正常播放时间。最后几十毫秒只等待主线程，
	# 让混音继续走到目标；不能拿上一物理帧缓存的显示进度代替接收时刻。
	lane.music_instance.set_timeline_position(target_us * 0.000001 - 0.5)
	var deadline := Time.get_ticks_msec() + 1500
	while Time.get_ticks_msec() < deadline:
		await physics_frame
		var left := target_us - roundi(lane.music_instance.get_audible_position() * 1_000_000)
		if left <= 45_000:
			if left > 0:
				OS.delay_usec(left)
			lane._sync(Time.get_ticks_usec())
			break
	_check(lane._clock.reliable and absi(lane.song_us - target_us) <= 20_000,
			"定位 %d，读数 %d" % [target_us, lane.song_us])


func _watch(seconds: float) -> void:
	var start := Time.get_ticks_usec()
	var max_back := 0
	var last: int = lane.song_us
	var switched := false
	while Time.get_ticks_usec() - start < seconds * 1_000_000:
		await physics_frame
		max_back = maxi(max_back, last - lane.song_us)
		last = lane.song_us
		if lane.session.mode != Mode.SKIP:
			switched = true
	print("CLOCK watch back=", max_back, " switched=", switched, " song=", last)
	_check(not switched, "混音未过标记时保持原走法")
	_check(max_back == 0, "非定位时进度不回摆")


func _run() -> void:
	if AudioServer.get_driver_name() != "Dummy":
		push_error("请指定 --audio-driver Dummy")
		quit(1)
		return
	var original := Input.use_accumulated_input
	var delay := InputDelay.new()
	root.add_child(delay)
	var screen = load("res://demo/start_screen.tscn").instantiate()
	root.add_child(screen)
	lane = screen._runner
	lane.song_mode_practice = true
	lane._start_at_ms = 0
	await create_timer(0.35).timeout
	await _press_sampling(delay)
	await _identity_and_pause(original)
	await _short_stall()
	await _switch_song(screen, original)
	await _move_to(14_340_000)
	var count: int = lane.session.judge.history.size()
	_stall(385)
	var raw := roundi(lane.music_instance.get_audible_position() * 1_000_000)
	_click()
	_check(lane.session.judge.history.size() == count + 1, "停顿期间操作不丢失")
	if lane.session.judge.history.size() > count:
		var record: Dictionary = lane.session.judge.history.back()
		_check(abs(record.song_us - raw) < 10_000, "记录原始插值歌时")
		_check(not record.judged and record.delta == 0, "混音已停，不领未来主拍")
	await _watch(0.17)
	await _move_to(14_340_000)
	lane.pause_run()
	OS.delay_msec(385)
	lane.resume_run(lane.music_event)
	await _watch(0.17)
	await _move_to(15_340_000)
	_check(lane.session.mode == Mode.SKATES, "音频真实前进后切换")
	_stall(320)
	_click()
	await process_frame
	lane.music_instance.set_timeline_position(13.4)
	await create_timer(0.28).timeout
	_check(lane.session.mode == Mode.SKIP and lane.song_us < 14_690_000, "停顿后跨帧向后定位可接管")
	await _move_to(15_340_000)
	await _move_to(3_340_000)
	_check(lane.session.mode == Mode.SKIP, "主动后退能回到前一个乐段")

	# 只卡主线程时，声音仍在前进，输入不能受到保护逻辑影响。
	var before: int = lane.song_us
	OS.delay_msec(1330)
	_click()
	var ordinary: Dictionary = lane.session.judge.history.back()
	_check(ordinary.judged and ordinary.song_us > before + 1_250_000,
			"普通长帧照常判拍，歌时推进 %d μs，已判定 %s" % [ordinary.song_us - before, ordinary.judged])
	await _watch(0.2)

	await _move_to(lane.duration_us - 200_000)
	_stall(380)
	print("CLOCK tail before raw=", lane.music_instance.get_audible_position(), " song=", lane.song_us)
	await process_frame
	await process_frame
	print("CLOCK tail after song=", lane.song_us, " playing=", lane.music_instance.is_playing(), " ended=", lane.ended)
	_check(not lane.ended and lane.music_instance.is_playing(), "混音停滞不得截断尾声")
	lane.pause_run()
	OS.delay_msec(380)
	_check(lane.music_instance.get_paused(), "尾声保护不覆盖用户暂停")
	lane.resume_run(lane.music_event)
	await process_frame
	await process_frame
	_check(not lane.ended and lane.music_instance.is_playing(), "片尾暂停后仍可听完尾声")
	await create_timer(0.7).timeout
	_check(lane.ended and screen._result.visible, "真实片尾只结算一次")
	_check(Input.use_accumulated_input == original, "结算归还原始积压设置")
	screen.queue_free()
	delay.queue_free()
	await create_timer(0.2).timeout
	print("CLOCK_CHECKS=", checks, " FAILURES=", failures)
	quit(1 if failures else 0)
