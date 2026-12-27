extends SceneTree

## godot --headless --audio-driver Dummy --script res://tools/beat_lab/check.gd
## 在独立测试目录验证保存流程，不改项目正式拍表，结束后清理测试副本。
const Draft := preload("res://tools/beat_lab/draft.gd")
const Beats := preload("res://tools/beat_lab/library.gd")
const Judge := preload("res://demo/skating/beat_judge.gd")
const SONGS := [
	["Snail's House - あめあがりのうた", 160, 160, 73000, 421],
	["しゃろう - 223 AM", 180, 90, 1000, 295],
	["しゃろう - 週末京都現実逃避", 180, 90, 3000, 377],
]
var checks := 0
var failures := 0
var folder := "res://.godot/beat-check-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func _pulses(bpm: float, first_us: int, drift := false) -> AudioStreamWAV:
	var audio := AudioStreamWAV.new()
	audio.mix_rate = roundi(AudioServer.get_mix_rate())
	audio.format = AudioStreamWAV.FORMAT_16_BITS
	var pcm := PackedByteArray()
	pcm.resize(audio.mix_rate * 30 * 2)
	var at := float(first_us)
	while at < 30000000.0 and bpm > 0:
		var frame := roundi(at * audio.mix_rate * 0.000001)
		for j in mini(512, (pcm.size() >> 1) - frame):
			var t := float(j) / audio.mix_rate
			pcm.encode_s16(2 * (frame + j), roundi(17000 * exp(-200 * t) * sin(TAU * 1600 * t)))
		at += 60000000.0 / bpm
		if drift:
			bpm += 0.62
	audio.data = pcm
	return audio


func _synthetic() -> void:
	for pair in [[123.45, 137000], [90.125, 203000], [137.5, 102000]]:
		var expected: float = pair[0]
		var offset: int = pair[1]
		var fit := Draft.Scan.new().analyze(_pulses(expected, offset))
		_check(not fit.has("error"), "稳定测试脉冲应能估拍")
		if fit.has("error"):
			continue
		var grid := Beats.times(fit.bpm, fit.first_us, 30000000)
		var maximum := 0
		for i in grid.size():
			maximum = maxi(maximum, absi(grid[i] - offset - roundi(60000000.0 * i / expected)))
		print("Pulse ", expected, " @ ", offset, "us => ", fit.bpm, " @ ", fit.first_us,
			"us, beats=", grid.size(), " max_error=", maximum, "us")
		_check(absf(fit.bpm - expected) <= 0.02 and maximum <= 3000, "非整数速度、相位和逐拍误差")
		_check(fit.reliability == "review", "稳定脉冲应通过固定拍速检测")
	var silent := Draft.Scan.new().analyze(_pulses(0.0, 0))
	_check(silent.has("error") and not silent.has("bpm"), "静音不报速度")
	var drift := Draft.Scan.new().analyze(_pulses(110.0, 180000, true))
	_check(drift.get("reliability") == "low", "渐变速不能作为可靠固定拍速")
	_check(Beats.times(NAN, 0, 1000000).is_empty() and Beats.times(0, 0, 1000000).is_empty(),
			"无效 BPM 不能生成拍表")


func _check_map(path: String) -> void:
	var source := folder.path_join(path.get_file())
	if DirAccess.make_dir_recursive_absolute(folder) != OK or DirAccess.copy_absolute(path, source) != OK:
		_check(false, "建立临时曲库")
		return
	var song := Draft.new()
	var error := song.open(source, folder)
	_check(error.is_empty(), error)
	if error.is_empty():
		song.audio.resource_path = source
		var event := ChirpEvent.new()
		var instrument := ChirpInstrument.new()
		instrument.streams.append(song.audio)
		event.instruments.append(instrument)
		_confirm(song, event)
	if FileAccess.file_exists(song.map_path()):
		DirAccess.remove_absolute(song.map_path())
	DirAccess.remove_absolute(source)
	DirAccess.remove_absolute(folder)


func _confirm(song: Draft, event: ChirpEvent) -> void:
	var original := Beats.for_event(event, folder)
	_check(original.is_empty(), "未生成配置时禁用判拍")
	var source := song.path
	song.edit(123.45, 137000)
	var report := song.report()
	_check(not report.confirmed and not Beats.valid_map(report, song.sha, song.duration_us), "草稿必须被拒绝")
	_check(not FileAccess.file_exists(song.map_path()) and Beats.for_event(event, folder) == original,
		"分析和编辑不能改写正式表")
	song.path = "res://demo/Music/" + SONGS[1][0] + ".mp3"
	_check(not song.save_confirmed().is_empty() and not FileAccess.file_exists(song.map_path()),
		"分析后替换音源，禁止发布旧结果")
	song.path = source
	_check(song.save_confirmed().is_empty(), "首次确认")
	_check(song.save_confirmed().is_empty(), "已确认拍表可再次确认")
	var published := Beats.for_event(event, folder)
	_check(published == song.beats and published != original, "正式判定读回完整的已确认拍表")
	if published.size() < 3:
		return
	var judge := Judge.new()
	for error in [-90001, -90000, 90000, 90001]:
		judge.reset(published, song.duration_us)
		var press := judge.press(published[2] + error, 12345, "touch", 1)
		_check(press.error_us == error and press.delta == (100 if absi(error) <= 90000 else 0),
			"新表微秒判定边界 %d" % error)
		var again := judge.press(published[2], 98765, "mouse", -1)
		_check(again.accent and judge.score == 100, "同一拍不补发分数")
	song.edit(156, 62000)
	_check(Beats.for_event(event, folder) == published, "再次编辑后仍只读取上次确认值")
	var record: Dictionary = Beats.read_tracks(folder)[source.get_file()]
	_check(not Beats.valid_map(record, "0".repeat(64), song.duration_us), "拒绝不匹配的内容散列")
	_check(not Beats.valid_map(record, song.sha, song.duration_us + 1), "拒绝不匹配的时长")
	for field in ["bpm", "duration_us", "version", "confirmed", "audio_sha256", "first_us", "beats_us"]:
		var bad := record.duplicate(true)
		bad[field] = {}
		_check(not Beats.valid_map(bad, song.sha, song.duration_us), "拒绝非预期类型 " + field)
	record.beats_us[2] += 1
	_check(not Beats.valid_map(record, song.sha, song.duration_us), "逐拍时间和参数必须一致")
	var file := FileAccess.open(song.map_path(), FileAccess.WRITE)
	file.store_string(JSON.stringify({"version": 1, "tracks": {source.get_file(): report}}))
	file.close()
	_check(not song.save_confirmed().is_empty(), "不覆盖其他窗口的更新")
	_check(Beats.for_event(event, folder) == original, "草稿不能用于判分")


func _songs() -> void:
	for row in SONGS:
		var stem: String = "res://demo/Music/" + row[0]
		var event: ChirpEvent = load(stem + ".tres")
		var song := Draft.new()
		var err := song.open(stem + ".mp3")
		_check(err.is_empty(), err)
		if not err.is_empty():
			continue
		var fit := song.estimate
		print(row[0], " pulse=", fit.pulse_bpm, " bpm=", fit.bpm, " phase=", fit.first_us,
			"us, delta=", fit.first_us - row[3], "us, quality=", fit.reliability)
		_check(absf(fit.pulse_bpm - row[1]) < 0.01 and absf(fit.bpm - row[2]) < 0.01, "波形独立估速及分组")
		_check(absi(fit.first_us - row[3]) <= 5000, "估计相位与校对表相差不超过 5 ms")
		_check(fit.reliability == "review", "三曲的固定拍速应有支持")
		_check(song.bpm == row[2] and song.first_us == row[3] and song.beats.size() == row[4],
			"打开时优先显示人工校对值")
		_check(song.beats == Beats.for_event(event), "原 MP3 与导入流的拍表一致")
		if row == SONGS[0]:
			_check_map(song.path)
			var shifted := event.duplicate(true) as ChirpEvent
			shifted.instruments[0].start_offset = 0.12
			_check(Beats.for_event(shifted).is_empty(), "裁剪时禁用拍表")
			shifted.instruments[0].start_offset = 0
			shifted.instruments[0].loop = true
			_check(Beats.for_event(shifted).is_empty(), "循环时禁用拍表")
			shifted.instruments[0].loop = false
			var pitch := ChirpAutomation.new()
			pitch.target = ChirpAutomation.Target.PITCH
			shifted.automations.append(pitch)
			_check(Beats.for_event(shifted).is_empty(), "音高自动化时禁用拍表")


## 与 Chirp.events 对裸 MP3 的包装一致。验证本局有可听时间线，且不会改写选歌事件。
func _plain_mp3() -> void:
	var event := ChirpEvent.new()
	var instrument := ChirpInstrument.new()
	instrument.streams.append(load("res://demo/Music/" + SONGS[1][0] + ".mp3"))
	event.instruments.append(instrument)
	var lane = load("res://demo/runner_demo.tscn").instantiate()
	lane.music_event = event
	lane.start_delay_seconds = 0.0
	root.add_child(lane)
	var deadline := Time.get_ticks_msec() + 2500
	while lane.song_us < 640000 and Time.get_ticks_msec() < deadline:
		await process_frame
	_check(lane.duration_us > 0 and lane.raw_song_us > 0, "已校对的普通 MP3 可读取歌时")
	_check(event.sheet_mode == ChirpEvent.SheetMode.SIMULTANEOUS, "本局不能改写选歌事件")
	if lane.music_instance != null:
		var heard := roundi(lane.music_instance.get_audible_position() * 1000000.0)
		for i in 2:
			for down in [true, false]:
				var press := InputEventMouseButton.new()
				press.button_index = MOUSE_BUTTON_LEFT
				press.position = Vector2(180, 440)
				press.pressed = down
				root.push_input(press, true)
		var history: Array = lane.session.judge.history
		_check(history.size() == 2 and lane.session.judge.score == 100, "普通 MP3 的同拍两次初按")
		if history.size() == 2:
			_check(absi(heard - history[0].song_us) < 10000 and history[0].beat_us == 667667,
					"按下使用可听歌时")
	lane.queue_free()
	await create_timer(0.15).timeout


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_synthetic()
	_songs()
	await _plain_mp3()
	print("BEAT_LAB_CHECKS=", checks, " FAILURES=", failures)
	quit(1 if failures else 0)
