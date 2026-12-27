extends SceneTree

## godot --headless --audio-driver Dummy --max-fps 60 --script res://tools/xiaopai/check_pause_settings.gd
## 每次运行使用独立的临时设置目录，所有初始值均在场景进入树之前指定。
var folder := "res://.godot/pause-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
var path := folder.path_join("settings.cfg")
var checks := 0
var failures := 0
var screen
var runner
var settings
var pause: Button
var gear: Button
var toggle: Button
var close: Button
var hint: Control


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)
	return ok


func _tap(point: Vector2, touch := false) -> void:
	for down in [true, false]:
		var event: InputEvent
		if touch:
			event = InputEventScreenTouch.new()
		else:
			var mouse := InputEventMouseButton.new()
			mouse.button_index = MOUSE_BUTTON_LEFT
			event = mouse
		event.position = point
		event.pressed = down
		root.push_input(event, true)


func _click(button: Button, touch := false) -> void:
	_check(button.is_visible_in_tree() and not button.disabled, "按钮可操作 " + button.name)
	_tap(button.get_global_rect().get_center(), touch)


func _escape() -> void:
	for down in [true, false]:
		var key := InputEventKey.new()
		key.keycode = KEY_ESCAPE
		key.pressed = down
		root.push_input(key, true)


func _playing(enabled: bool) -> bool:
	var deadline := Time.get_ticks_msec() + 2000
	while Time.get_ticks_msec() < deadline:
		if runner.song_us > 0 and runner.is_physics_processing() and not runner._waiting_for_audio \
				and hint.is_visible_in_tree() == enabled:
			return true
		await process_frame
	return false


func _load_screen(enabled: bool) -> bool:
	screen = load("res://demo/start_screen.tscn").instantiate()
	screen.settings_path = path
	root.add_child(screen)
	runner = screen._runner
	runner._start_at_ms = 0
	pause = screen.get_node("%PauseButton")
	settings = screen.get_node("%Settings")
	gear = settings.get_node("%SettingsButton")
	toggle = settings.get_node("%QteToggle")
	close = settings.get_node("%CloseSettings")
	hint = runner.get_node("HUD/QteHint")
	_check(not gear.is_visible_in_tree() and not hint.is_visible_in_tree(), "准备阶段不显示齿轮或提示")
	_check(runner.qte_enabled == enabled, "新局读取开关 " + str(enabled))
	return _check(await _playing(enabled), "开播后提示跟随设置 " + str(enabled))


func _open() -> void:
	_click(gear)
	await process_frame
	_check(settings.is_open() and toggle.is_visible_in_tree(), "打开设置")
	_check(toggle.button_pressed == runner.qte_enabled, "开关外观与本局偏好一致")


func _enable() -> void:
	_click(pause, true)
	var frozen: int = runner.song_us
	var songs_open: bool = screen._song_panel_open
	var selected: int = screen._selected_song_index
	_check(gear.is_visible_in_tree() and not runner.is_physics_processing(), "触摸暂停显示设置入口")
	await _open()
	_click(toggle, true)
	_check(runner.qte_enabled and FileAccess.file_exists(path), "触摸开启后立即保存")
	_check(not hint.is_visible_in_tree() and runner.song_us == frozen, "暂停期间不预演或推进歌时")
	_escape()
	await create_timer(0.25).timeout
	if not _check(not settings.is_open() and gear.is_visible_in_tree() and screen._runner == runner,
			"Esc 只关闭设置"):
		return
	_check(screen._song_panel_open == songs_open and screen._selected_song_index == selected,
			"关闭设置保留原来的歌单状态与选择")
	await _open()
	_tap(pause.get_global_rect().get_center())
	await create_timer(0.25).timeout
	_check(not runner.is_physics_processing() and runner.song_us == frozen, "遮罩不透传到底层继续按钮")
	_check(not settings.is_open(), "点击遮罩关闭设置")
	if not settings.is_open():
		await _open()
		_tap(pause.get_global_rect().get_center(), true)
		await process_frame
		_check(not settings.is_open() and not runner.is_physics_processing(), "触摸遮罩只关闭设置")
	if settings.is_open():
		_click(close)
		await process_frame
	_click(pause)
	_check(await _playing(true), "同一局继续时立即跟随当前主拍")
	_check(not gear.is_visible_in_tree() and runner.session.judge.history.is_empty(),
			"暂停与设置操作不会被当成游玩输入")


func _score_and_switch() -> void:
	var beats: PackedInt64Array = runner.SongBeats.for_event(runner.music_event)
	if not _check(beats.size() > 3, "默认曲目应有可用拍表"):
		return
	var latency: float = root.get_node("Chirp").get_output_latency()
	# 恢复后的第一次输入可能比下一次物理刷新更早送到。
	runner.pause_run()
	runner.resume_run(runner.music_event)
	runner.music_instance.set_timeline_position(beats[3] * 0.000001 + latency)
	runner.music_instance.set_paused(true)
	var target: Vector2 = hint.target_position()
	_tap(target)
	_check(hint.visible and hint.get("_flash_us") >= 0, "恢复首帧按下得分也应显示命中反馈")
	_tap(target, true)
	_check(runner.session.judge.history.size() == 2 and runner.session.judge.score == 100,
			"提示区域可正常输入，同拍重复按下只记一次分")
	_click(pause)
	_check(not hint.is_visible_in_tree() and runner.session.judge.score == 100, "再暂停隐藏提示并保留分数")
	_click(pause)
	_check(await _playing(true) and runner.session.judge.score == 100, "继续后接回当前节拍")
	# 仅修改事件副本。裁剪音频会让本曲拍表失效。
	var uncharted := runner.music_event.duplicate(true) as ChirpEvent
	uncharted.instruments[0].start_offset = 0.02
	runner.pause_run()
	runner.resume_run(uncharted)
	_check(await _playing(false) and runner.qte_enabled, "新曲无拍表时保留设置并隐藏旧曲提示")
	_tap(Vector2(180, 480))
	_check(runner.session.judge.history.size() == 1 and runner.session.judge.score == 0,
			"无拍表时仍能操作且不判拍")


func _disable() -> void:
	_click(pause)
	var previous_back := quit_on_go_back
	await _open()
	_check(not quit_on_go_back, "设置打开时由游戏接管系统返回")
	screen.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await process_frame
	_check(not settings.is_open() and not runner.is_physics_processing() and quit_on_go_back == previous_back,
			"系统返回仅关闭设置并还原原先的返回策略")
	await _open()
	_click(toggle)
	_check(not runner.qte_enabled, "鼠标关闭提示")
	_click(close, true)
	await create_timer(0.25).timeout
	_check(not settings.is_open() and not runner.is_physics_processing(), "返回暂停页")
	_click(pause)
	_check(await _playing(false) and runner.session.judge.history.is_empty(), "关闭后本局不再提示")


func _run() -> void:
	if not _check(DirAccess.make_dir_absolute(folder) == OK, "建立测试设置目录"):
		quit(1)
		return
	if await _load_screen(false):
		await _enable()
		if is_instance_valid(runner) and runner.is_physics_processing():
			await _score_and_switch()
	screen.queue_free()
	await process_frame
	if await _load_screen(true):
		await _disable()
	screen.queue_free()
	await process_frame
	await _load_screen(false)
	screen.queue_free()
	await create_timer(0.2).timeout
	if FileAccess.file_exists(path):
		_check(DirAccess.remove_absolute(path) == OK, "清理临时配置")
	_check(DirAccess.remove_absolute(folder) == OK, "清理临时目录")
	print("PAUSE_SETTINGS_CHECKS=", checks, " FAILURES=", failures)
	quit(1 if failures else 0)
