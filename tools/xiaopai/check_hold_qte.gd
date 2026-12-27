extends SceneTree

## godot --headless --audio-driver Dummy --max-fps 60 --script res://tools/xiaopai/check_hold_qte.gd
## 故意让游玩时长、可听歌时及系统时间不同，避免误用按下歌时加上持有时长。
const Session := preload("res://demo/skating/play_session.gd")
const Mode := preload("res://demo/xiaopai.gd").Mode
const START := 30_000
const TICKS := 12_000_000
const END := 2_500_000
const POINT := Vector2(180, 430)
var beats := PackedInt64Array([1_000_000, 1_500_000, 2_000_000, 2_460_000])
var game := Session.new()
var mode: int
var touch := false
var checks := 0
var failures := 0
var ticks := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		push_error("%s %s %s" % [Mode.keys()[mode], "touch" if touch else "mouse", label])
	return ok


func _button(down: bool, offset := Vector2.ZERO) -> InputEvent:
	var event: InputEvent
	if touch:
		event = InputEventScreenTouch.new()
		event.index = 3
	else:
		event = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
	event.position = POINT + offset
	event.pressed = down
	return event


func _drag(offset: Vector2) -> InputEvent:
	var event: InputEvent
	if touch:
		event = InputEventScreenDrag.new()
		event.index = 3
	else:
		event = InputEventMouseMotion.new()
		event.button_mask = MOUSE_BUTTON_MASK_LEFT
	event.position = POINT + offset
	return event


func _send(event: InputEvent, elapsed: int, song_us: int, valid := true) -> bool:
	return game.input(event, START + elapsed, song_us, TICKS + elapsed, valid)


func _start(song_us := 1_000_000) -> void:
	game.reset(mode, beats, END)
	_send(_button(true), 0, song_us)


func _boundaries() -> void:
	for elapsed in [219_999, 220_000, 220_001]:
		_start()
		_check(game.held_us() == 0, "初按开始计时")
		game.advance_to(START + elapsed)
		_check(game.held_us() == elapsed and game.judge.score == 100, "持有不自动得分")
		_send(_button(false), elapsed, 1_500_000)
		var count := 2 if elapsed >= 220_000 else 1
		_check(game.judge.score == count * 100 and game.judge.history.size() == count
				and game.held_us() == -1, "长按门槛 %d" % elapsed)
	for error in [-90_001, -90_000, -1, 0, 1, 90_000, 90_001]:
		_start(1_200_000)
		_send(_button(false), 410_000, 1_500_000 + error)
		if not _check(game.judge.history.size() == 2, "拍外按下仍判松手"):
			continue
		var first := game.judge.history[0]
		var last := game.judge.history[1]
		_check(first.kind == "press" and first.delta == 0 and last.kind == "release"
				and first.id == last.id and last.id == 1 and last.source == first.source
				and last.pointer == (3 if touch else -1), "头尾共用接触编号与来源")
		_check(last.ticks_us == TICKS + 410_000 and last.song_us == 1_500_000 + error
				and last.beat_us == 1_500_000 and last.error_us == error, "松手时间与有符号误差")
		var hit := absi(error) <= 90_000
		_check(last.judged and last.accent == hit and last.delta == (100 if hit else 0)
				and game.judge.score == last.delta, "尾拍误差 %d" % error)
		if mode == Mode.SKATES:
			_check(game.ground.action == "coast" and game.ground.speed == 225.0, "尾拍不影响余速")


func _ownership() -> void:
	_start()
	game.advance_to(START + 1_400_000)
	_check(game.judge.history.size() == 1 and game.judge.score == 100, "不自动领取中间拍")
	_send(_button(false), 1_460_000, 2_460_000)
	_check(game.judge.score == 200, "长按跨多个节拍只计首尾")
	_check(not _send(_button(false), 1_460_001, 2_460_001), "不能重复松手")
	_send(_button(true), 1_460_002, 2_460_002)
	var again := game.judge.history.back() as Dictionary
	_check(again.kind == "press" and again.id == 2 and again.accent and again.delta == 0
			and game.judge.score == 200, "尾拍与下一次初按共用拍点，接触编号连续")
	_start()
	_send(_button(false), 220_000, 1_090_000)
	_check(game.judge.score == 100, "头尾落在同一拍只计一次")
	_start()
	for device in [1, InputEvent.DEVICE_ID_EMULATION]:
		var other := _button(false)
		other.device = device
		_check(not _send(other, 300_000, 1_500_000), "非原设备不能松手")
	var foreign := _button(false)
	if touch:
		foreign.index = 4
	else:
		foreign.button_index = MOUSE_BUTTON_RIGHT
	_check(not _send(foreign, 310_000, 1_500_000) and game.held_us() == 310_000,
			"其他指针不能截断持有")
	_check(not _send(_button(true), 320_000, 1_500_000), "重复初按无效")
	_send(_button(false), 330_000, 1_500_000)
	_check(game.judge.score == 200 and game.judge.history.size() == 2, "原指针可正常收尾")


func _swipes() -> void:
	for offset in [Vector2(16, 0), Vector2(-16, 0), Vector2(0, 16), Vector2(0, -16)]:
		_start()
		_send(_drag(offset), 240_000, 1_300_000)
		_send(_drag(Vector2.ZERO), 260_000, 1_350_000)
		_check(game.held_us() == -1, "越线后移回原点不能恢复长按")
		_send(_button(false), 500_000, 1_500_000)
		_check(game.judge.score == 100 and game.airborne == (offset.y < 0), "划动保留动作和初按分")
		_start()
		_send(_button(false, offset), 500_000, 1_500_000)
		_check(game.judge.score == 100 and game.airborne == (offset.y < 0), "抬起才越线也不判尾拍")
	_start()
	_send(_button(false, Vector2(15, 15)), 500_000, 1_500_000)
	_check(game.judge.score == 200, "两个方向均未越线的抖动有效")


func _interruptions() -> void:
	_start()
	var canceled := _button(false)
	canceled.canceled = true
	_send(canceled, 500_000, 1_500_000)
	_check(game.held_us() == -1 and game.judge.score == 100, "系统取消不发尾拍")
	_start()
	game.advance_to(START + 300_000)
	game.interrupt(1_300_000, TICKS + 300_000)
	_send(_button(false), 500_000, 1_500_000)
	_check(game.held_us() == -1 and game.judge.score == 100, "暂停后不补松手")
	_start()
	game.reset(mode, beats, END)
	_send(_button(false), 500_000, 1_500_000)
	_check(game.held_us() == -1 and game.judge.history.is_empty(), "换曲清除旧接触")
	game.reset(mode, PackedInt64Array(), END)
	_send(_button(true), 0, 1_000_000)
	_send(_button(false), 500_000, 1_500_000)
	_check(game.judge.score == 0, "无拍表不计分")
	game.reset(mode, beats, END)
	_send(_button(true), 0, 1_000_000, false)
	_send(_button(false), 500_000, 1_500_000)
	_check(game.judge.score == 0, "无可信初按不启动持有计时")
	_start()
	_send(_button(false), 500_000, 1_500_000, false)
	game.advance_to(START + 600_000)
	_check(game.judge.score == 100 and game.held_us() == -1, "失去可信歌时不判松手也不补判")
	for end in [END - 1, END, END + 1]:
		_start()
		_send(_button(false), 1_500_000, end)
		_check(game.judge.score == (200 if end < END else 100), "曲终边界 %d" % end)


func _movement() -> void:
	_start()
	game.advance_to(START + 150_000)
	game.set_mode((mode + 1) % Mode.size())
	_send(_button(false), 220_000, 1_500_000)
	_check(game.judge.score == 200, "走法切换不重置持有时长")
	_start()
	_send(_button(false, Vector2(0, -20)), 20_000, 1_020_000)
	_send(_button(true), 520_000, 1_500_000)
	_check(game.airborne, "空中开始长按")
	game.advance_to(START + 920_000)
	_check(not game.airborne and game.held_us() == 400_000, "落地不取消持有")
	_send(_button(false), 1_000_000, 2_000_000)
	_check(game.judge.score == 300, "落地动作与松手计分互相独立")


func _scene() -> void:
	var lane = load("res://demo/runner_demo.tscn").instantiate()
	lane.start_delay_seconds = 0.0
	root.add_child(lane)
	var deadline := Time.get_ticks_msec() + 2000
	while lane.song_us == 0 and Time.get_ticks_msec() < deadline:
		await process_frame
	if _check(lane.song_us > 0, "实际跑道正常开播"):
		var grid: PackedInt64Array = lane.SongBeats.for_event(lane.music_event)
		var latency: float = root.get_node("Chirp").get_output_latency()
		lane.clock_ticks = func(): return ticks
		ticks = lane._origin_us + 2_000_000
		for i in 4:
			touch = i >= 2
			lane.qte_enabled = touch
			lane.music_instance.set_paused(false)
			lane.music_instance.set_timeline_position(grid[i + 2] * 0.000001 + latency)
			lane.music_instance.set_paused(true)
			root.push_input(_button(i % 2 == 0), true)
			_check(lane.session.judge.score == (i + 1) * 100, "真实输入按可听歌时计分 %d" % i)
			ticks += 220_000
		root.push_input(_button(true), true)
		lane._finish(ticks + 500_000)
		root.push_input(_button(false), true)
		_check(lane.ended and lane.session.held_us() == -1 and lane.session.judge.score == 400,
				"曲终中断接触，不生成松手分")
	lane.queue_free()
	await create_timer(0.15).timeout


func _run() -> void:
	for walk in Mode.values():
		mode = walk
		for is_touch in [false, true]:
			touch = is_touch
			_boundaries()
			_ownership()
			_swipes()
			_interruptions()
			_movement()
	await _scene()
	print("HOLD_QTE_CHECKS=", checks, " FAILURES=", failures)
	quit(1 if failures else 0)
