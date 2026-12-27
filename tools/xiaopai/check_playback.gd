extends SceneTree

## -- --full [1|2|3] 不跳转、不输入，以原速播放指定曲目到自然结算。
## 默认逐一定位三首歌的轮滑段，拍点按实际发声时间读取。
const Beats := preload("res://demo/skating/song_beats.gd")
const Actor := preload("res://demo/xiaopai.gd")
var checks := 0
var failures := 0
var finishes := 0
var captures := ""
var screen
var lane


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, detail: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(detail)


func _visible_clip(player: Actor, key: String) -> void:
	var pose = player.get_node_or_null("SkatePose")
	_check(pose != null and pose.is_visible_in_tree() and pose.animation == key and pose.has_art()
		and player.self_modulate.a == 0, "屏幕上只应显示 " + key)


func _capture(file: String) -> void:
	if captures.is_empty() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	_check(img.save_png(captures.path_join(file + ".png")) == OK, "保存截图 " + file)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--capture" in args:
		captures = args[args.find("--capture") + 1]
	screen = load("res://demo/start_screen.tscn").instantiate()
	root.add_child(screen)
	var number := 1
	var index := args.find("--full")
	if index >= 0 and index + 1 < args.size() and args[index + 1].is_valid_int():
		number = args[index + 1].to_int()
		if number < 1 or number > 3:
			push_error("完整播放仅支持内置曲序 1、2、3")
			quit(1)
			return
		var song: ChirpEvent = root.get_node("Chirp").events.get_event(screen._song_paths[number - 1])
		screen._switch_level(song, false)
	lane = screen._runner
	lane.song_mode_practice = true
	lane.finished.connect(func(_score): finishes += 1)
	var start := Time.get_ticks_msec()
	while lane.music_instance == null and Time.get_ticks_msec() - start < 3500:
		await process_frame
	if lane.music_instance == null:
		push_error("未自动开播")
		quit(1)
		return
	if "--full" in args:
		await _full(number)
	else:
		await _sections()
	screen.queue_free()
	await create_timer(0.25).timeout
	print("PLAYBACK_CHECKS=", checks, " FAILURES=", failures)
	quit(1 if failures else 0)


func _full(number: int) -> void:
	var start := Time.get_ticks_msec()
	var modes := {}
	var segments := 0
	var last := -1
	var last_us := 0
	var regression := 0
	while not lane.ended and Time.get_ticks_msec() - start < lane.duration_us / 1000.0 + 8000:
		regression = maxi(regression, last_us - lane.song_us)
		last_us = lane.song_us
		var mode: int = lane.session.mode
		if last != mode:
			last = mode
			segments += 1
			modes[mode] = true
			print("AUTO ", lane.song_us, " us mode=", mode)
		await physics_frame
	await create_timer(0.35).timeout
	_check(segments == [11, 10, 11][number - 1] and modes.size() == 4, "各乐段只切换一次")
	_check(regression == 0, "无主动跳转时歌时回退 %d 微秒" % regression)
	_check(lane.ended and finishes == 1 and screen._result.visible, "仅结算一次")
	_check(lane.session.judge.history.is_empty() and lane.session.judge.score == 0, "不操作正常通关")
	_check(not lane.music_instance.is_playing(), "曲终停止音乐")
	print("AUTO_FINISH song=", number, " seconds=", (Time.get_ticks_msec() - start) / 1000.0,
			" max_back_us=", regression, " score=", lane.session.judge.score)
	await _capture("finish")


func _sections() -> void:
	var count := 0
	for i in screen._song_paths.size():
		var song: ChirpEvent = root.get_node("Chirp").events.get_event(screen._song_paths[i])
		if i > 0:
			lane.pause_run()
			lane.resume_run(song)
		var grid := Beats.for_event(song)
		_check(lane.session.judge.score == 0, "新曲清零")
		for mark in lane.Timeline.new(song).marks:
			if mark.marker.name != "walk.skates":
				continue
			count += 1
			var beat := grid[grid.bsearch(roundi((mark.time + 0.8) * 1_000_000))]
			await _section(count, beat, count % 2 == 0)
	_check(count == 8, "三曲八段")
	lane.music_instance.set_timeline_position(lane.duration_us * 0.000001 - 0.25)
	await create_timer(0.7).timeout
	_check(lane.ended and finishes == 1 and screen._result.visible, "曲终只结算一次")
	_check(screen._total.text == str(lane.session.judge.score), "结算分数")
	await _capture("result")
	screen._return_to_menu()
	root.remove_child(screen)
	var preview = load("res://demo/xiaopai_preview.tscn").instantiate()
	root.add_child(preview)
	await create_timer(0.2).timeout
	await _capture("preview")
	_check(preview.session.mode == Actor.Mode.SKATES, "预览默认轮滑")
	_visible_clip(preview.player, "g.auto")
	_push(true, true)
	await create_timer(0.32).timeout
	_push(true, true, true)
	_push(true, false)
	await create_timer(0.48).timeout
	_check(preview.session.airborne and preview.session.view().jump == "high", "触屏长按上划高跳")
	_visible_clip(preview.player, "a.high.free")
	_check(preview.session.judge.history.size() == 1 and not preview.session.judge.history[0].judged
			and preview.session.judge.score == 0, "预览未判拍")
	await _capture("high")
	preview.queue_free()


func _wait_for(song_time: int) -> bool:
	var start := Time.get_ticks_msec()
	while lane.music_instance.get_audible_position() * 1_000_000 < song_time:
		if Time.get_ticks_msec() - start > 2000 or lane.ended:
			return false
		await process_frame
	return true


func _section(index: int, beat: int, touch: bool) -> void:
	var judge = lane.session.judge
	var before: int = judge.history.size()
	var score: int = judge.score
	lane.music_instance.set_timeline_position((beat - 600_000) * 0.000001)
	# 160 BPM 时距前一拍 185 ms，90 BPM 时距前一拍约 477 ms。两者都在判定窗外。
	if not await _wait_for(beat - 190_000):
		_check(false, "音乐未推进")
		return
	_push(touch, true)
	await create_timer(0.04).timeout
	# 两类指针都各跑两次移动越线、两次只在松手时越线。
	if index % 4 in [1, 2]:
		_push(touch, true, true)
	_push(touch, false, false, true)
	_check(lane.session.mode == Actor.Mode.SKATES and lane.session.airborne, "轮滑段上划 %d" % index)
	_check(not lane.session.gesture.active and lane.session.contacts.size() >= 2 and lane.session.contacts[-2].kind == "up"
		and lane.session.contacts[-1].kind == "release", "越线与松手各记一次")
	if not await _wait_for(beat):
		_check(false, "未播放至主拍")
		return
	_push(touch, true)
	_push(touch, false)
	_check(judge.history.size() == before + 2, "按下数与上划、点按一致")
	if judge.history.size() != before + 2:
		return
	var swipe: Dictionary = judge.history[-2]
	var record: Dictionary = judge.history[-1]
	var after_swipe := maxi(0, score - 50)
	_check(swipe.judged and not swipe.accent and swipe.delta == after_swipe - score, "拍外上划只扣一次，最低零分")
	_check(record.source == ("touch" if touch else "mouse"), "输入来源")
	_check(record.beat_us == beat and record.delta == 100 and judge.score == after_swipe + 100, "上划后踩拍正常增分")
	_check(lane.session.view().action == "spin" and lane.session.view().accent, "踩拍转身")
	_visible_clip(lane.player, "a.spin.hit")
	print("LIVE ", index, " ", record.source, " beat=", beat, " error=", record.error_us, " score=", judge.score)
	await create_timer(0.065).timeout
	if index == 1:
		await _capture("spin")
	# 读到触地后首批物理帧再核对，避免把上一张截图花费的时间算成下一段等待。
	var landing: int = lane.session.air.land_us
	var deadline := Time.get_ticks_msec() + 1400
	while lane.session.now_us < landing + 100_000 and Time.get_ticks_msec() < deadline:
		await physics_frame
	_check(lane.session.ground.action == "arc" and not lane.session.airborne,
		"第 %d 段落地单脚弧滑，触地时间差 %d μs" % [index, lane.session.now_us - landing])
	_visible_clip(lane.player, "g.arc.%d.hit" % lane.session.ground.foot)
	if index == 2:
		await _capture("arc")


func _push(touch: bool, down: bool, drag := false, release_swipe := false) -> void:
	var event: InputEvent
	if touch:
		event = InputEventScreenDrag.new() if drag else InputEventScreenTouch.new()
		event.index = 0
	elif drag:
		var motion := InputEventMouseMotion.new()
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		event = motion
	else:
		var button := InputEventMouseButton.new()
		button.button_index = MOUSE_BUTTON_LEFT
		event = button
	event.position = Vector2(180, 334 if drag or release_swipe else 350)
	if not drag:
		event.pressed = down
	root.push_input(event, true)
