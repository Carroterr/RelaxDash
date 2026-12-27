extends SceneTree

## godot --headless --audio-driver Dummy --script res://tools/beat_lab/check_batch.gd
## 仅在本次运行专用的临时目录中测试生成、校准、复用与清理。
const Batch := preload("res://tools/beat_lab/batch.gd")
const Draft := preload("res://tools/beat_lab/draft.gd")
const Beats := preload("res://demo/skating/song_beats.gd")
const KNOWN := "测试.MP3"
const FRESH := "子目录/测试.MP3"
const RENAMED := "子目录/改过名.mp3"
const INVALID := "空文件.mp3"
const CONFIG := "beats.json"
const WAV := "WAV/脉冲.wav"

var folder := ProjectSettings.globalize_path("res://.godot/beat-batch-%d-%d" % [
	OS.get_process_id(), Time.get_ticks_usec()])
var config := folder.path_join(CONFIG)
var checks := 0
var failures := 0
var completed := false


func _check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)
	return ok


func _prepare() -> bool:
	if not _check(DirAccess.make_dir_absolute(folder.path_join(FRESH.get_base_dir())) == OK,
			"无法创建测试子目录"):
		return false
	for pair in [["しゃろう - 223 AM.mp3", KNOWN], ["Snail's House - あめあがりのうた.mp3", FRESH]]:
		var source := ProjectSettings.globalize_path("res://demo/Music/" + pair[0])
		if not _check(DirAccess.copy_absolute(source, folder.path_join(pair[1])) == OK,
				"无法复制本地测试音源 " + source):
			return false
	# 只改副本的 ID3v1 标签，让它作为新文件接受完整分析，音频采样保持不变。
	var file := FileAccess.open(folder.path_join(FRESH), FileAccess.READ_WRITE)
	if not _check(file != null, "无法写入临时标签"):
		return false
	var tag := "TAGBeatLab".to_ascii_buffer()
	tag.resize(128)
	file.seek_end()
	file.store_buffer(tag)
	file.close()
	return true


func _event(name: String) -> ChirpEvent:
	var path := folder.path_join(name)
	var stream: AudioStream
	if name.get_extension().to_lower() == "wav":
		stream = AudioStreamWAV.load_from_file(path)
	else:
		stream = AudioStreamMP3.load_from_file(path)
	stream.resource_path = ProjectSettings.localize_path(path)
	var instrument := ChirpInstrument.new()
	instrument.streams.append(stream)
	var event := ChirpEvent.new()
	event.instruments.append(instrument)
	return event


func _test() -> void:
	var known := _event(KNOWN)
	var fresh := _event(FRESH)
	_check(Beats.for_event(known, folder).is_empty(), "无配置时不使用旧内置拍表")
	var result := Batch.new().build(folder)
	if not _check(result.ok and result.total == 2 and result.analyzed == 1 and result.reused == 1
			and result.skipped == 0 and result.errors.is_empty(), "递归扫描两首 MP3：" + str(result)):
		return
	_check(ProjectSettings.globalize_path(result.path) == config, "应在音乐目录根部生成 beats.json")
	var data = JSON.parse_string(FileAccess.get_file_as_string(config))
	if not _check(data is Dictionary and data.get("version") == 1 and data.get("tracks") is Dictionary,
			"配置格式和版本"):
		return
	var tracks := Beats.read_tracks(folder)
	if not _check(tracks.size() == 2 and tracks.has_all([KNOWN, FRESH]), "按相对路径分开存储拍表"):
		return
	var original: Dictionary = tracks[KNOWN]
	var detected: Dictionary = tracks[FRESH]
	_check(original.source == "manual" and original.confirmed and original.first_us == 1000,
			"已有曲目沿用人工校准的起点")
	_check(detected.source == "auto" and not detected.confirmed and absf(detected.bpm - 160) < 0.01,
			"新音源应从波形估算速度")
	for name in [KNOWN, FRESH]:
		_check(tracks[name].audio_sha256 == FileAccess.get_sha256(folder.path_join(name)),
				"配置应绑定对应的音频版本 " + name)
	_check(Beats.for_event(known, folder) == PackedInt64Array(original.beats_us)
			and Beats.for_event(fresh, folder) == PackedInt64Array(detected.beats_us),
			"播放时应能分别读取人工和自动拍表")

	# 文件时间精确到秒。隔一秒再构建，避免同一秒重写相同内容而误判为复用。
	var modified := FileAccess.get_modified_time(config)
	var digest := FileAccess.get_sha256(config)
	OS.delay_msec(1100)
	result = Batch.new().build(folder)
	_check(result.ok and result.analyzed == 0 and result.reused == 2, "第二次扫描复用全部曲目")
	_check(modified == FileAccess.get_modified_time(config) and digest == FileAccess.get_sha256(config),
			"未变化的配置不能重新写入")

	var draft := Draft.new()
	var error := draft.open(folder.path_join(FRESH), folder)
	if not _check(error.is_empty(), "打开自动拍表失败：" + error):
		return
	draft.edit(123.45, 137000)
	error = draft.save_confirmed()
	if not _check(error.is_empty(), "人工校准保存失败：" + error):
		return
	_check(Beats.read_tracks(folder).get(KNOWN) == original, "单曲校准保留另一首曲目的全部数据")
	result = Batch.new().build(folder)
	tracks = Beats.read_tracks(folder)
	_check(result.ok and result.reused == 2 and result.analyzed == 0
			and tracks.get(KNOWN) == original, "重建保留其他曲目")
	_check(tracks[FRESH].source == "manual" and tracks[FRESH].confirmed
			and Beats.for_event(fresh, folder) == draft.beats, "重建后仍按人工校准的拍点判定")

	if not _check(DirAccess.rename_absolute(folder.path_join(FRESH), folder.path_join(RENAMED)) == OK
			and DirAccess.remove_absolute(folder.path_join(KNOWN)) == OK, "修改临时曲库失败"):
		return
	result = Batch.new().build(folder)
	tracks = Beats.read_tracks(folder)
	_check(result.ok and result.total == 1 and result.reused == 1 and tracks.size() == 1
			and tracks.has(RENAMED), "重命名迁移已有拍表并移除已删除曲目")
	_check(Beats.for_event(_event(RENAMED), folder) == draft.beats
			and Beats.for_event(known, folder).is_empty(), "改名仍可读人工拍表，删除后不回退")

	# 同名文件换了音源，不能沿用上一个版本的人工校准。
	var replacement := ProjectSettings.globalize_path("res://demo/Music/しゃろう - 223 AM.mp3")
	if not _check(DirAccess.copy_absolute(replacement, folder.path_join(RENAMED)) == OK, "替换临时音源"):
		return
	result = Batch.new().build(folder)
	_check(result.ok and Beats.read_tracks(folder).get(RENAMED) == original, "同路径替换音频后重新匹配拍表")
	_test_invalid()


func _test_invalid() -> void:
	var saved := FileAccess.get_file_as_string(config)
	var bad = JSON.parse_string(saved)
	bad.tracks[RENAMED].beats_us[1] += 1
	var file := FileAccess.open(config, FileAccess.WRITE)
	file.store_string(JSON.stringify(bad))
	file.close()
	var digest := FileAccess.get_sha256(config)
	var result := Batch.new().build(folder)
	_check(not result.ok and FileAccess.get_sha256(config) == digest, "发现损坏记录时保留原文件供修复")
	file = FileAccess.open(config, FileAccess.WRITE)
	file.store_string(saved)
	file.close()
	digest = FileAccess.get_sha256(config)
	var broken := FileAccess.open(folder.path_join(INVALID), FileAccess.WRITE)
	if not _check(broken != null, "无法创建无效输入样本"):
		return
	broken.close()
	result = Batch.new().build(folder)
	_check(result.ok and result.skipped == 1 and not result.errors.is_empty()
			and FileAccess.get_sha256(config) == digest, "跳过损坏的文件并保留有效拍表")
	_check(DirAccess.remove_absolute(folder.path_join(RENAMED)) == OK, "删除临时音源")
	result = Batch.new().build(folder)
	_check(not result.ok and FileAccess.get_sha256(config) == digest, "不允许用全无效输入覆盖已有配置")
	_check(DirAccess.remove_absolute(folder.path_join(INVALID)) == OK, "删除空文件")
	result = Batch.new().build(folder)
	_check(not result.ok and FileAccess.get_sha256(config) == digest, "不允许用空目录覆盖已有配置")
	completed = true


func _test_wav() -> bool:
	var directory := folder.path_join(WAV.get_base_dir())
	if not _check(DirAccess.make_dir_absolute(directory) == OK, "无法创建 WAV 测试目录"):
		return false
	# 12 秒、120 BPM 的短脉冲。从 137 ms 起独立放置 24 个起音，作为逐拍参考。
	var audio := AudioStreamWAV.new()
	audio.mix_rate = 48000
	audio.format = AudioStreamWAV.FORMAT_16_BITS
	var pcm := PackedByteArray()
	pcm.resize(12 * audio.mix_rate * 2)
	for i in 24:
		var start := (137 + 500 * i) * 48
		for j in 480:
			var t := float(j) / audio.mix_rate
			pcm.encode_s16(2 * (start + j), roundi(17000 * exp(-200 * t) * sin(TAU * 1600 * t)))
	audio.data = pcm
	var path := folder.path_join(WAV)
	if not _check(audio.save_to_wav(path) == OK, "无法保存临时 WAV"):
		return false
	var result := Batch.new().build(directory)
	if not _check(result.ok and result.total == 1 and result.analyzed == 1 and result.skipped == 0,
			"WAV 应通过批量分析：" + str(result)):
		return false
	var record: Dictionary = Beats.read_tracks(directory).get(WAV.get_file(), {})
	if not _check(Beats.playable(record) and record.source == "auto"
			and record.audio_sha256 == FileAccess.get_sha256(path), "WAV 配置应有效且与文件版本一致"):
		return false
	_check(absf(record.bpm - 120) <= 0.02, "WAV 应测得 120 BPM")
	var event := _event(WAV)
	var played := Beats.for_event(event, directory)
	if not _check(played.size() == 24 and played == PackedInt64Array(record.beats_us),
			"WAV 播放读取完整的 24 拍"):
		return false
	var maximum := 0
	for i in played.size():
		maximum = maxi(maximum, absi(played[i] - 137000 - i * 500000))
	print("WAV bpm=", record.bpm, " first_us=", played[0], " max_error_us=", maximum)
	_check(maximum <= 3000, "WAV 所有拍点与实际脉冲的偏差不超过 3 ms")
	var wav := event.instruments[0].streams[0] as AudioStreamWAV
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	return Beats.for_event(event, directory).is_empty()


func _initialize() -> void:
	if _check(DirAccess.make_dir_absolute(folder) == OK, "创建测试目录失败"):
		if _prepare():
			_test()
		_check(_test_wav(), "WAV 应完整通过回归，开启循环后禁用判拍")
		for name in [KNOWN, FRESH, RENAMED, INVALID, CONFIG, FRESH.get_base_dir(),
				WAV, WAV.get_base_dir().path_join(CONFIG), WAV.get_base_dir()]:
			var path := folder.path_join(name)
			if FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path):
				_check(DirAccess.remove_absolute(path) == OK, "清除临时文件失败 " + path)
		_check(DirAccess.remove_absolute(folder) == OK, "测试目录中出现额外文件 " + folder)
	_check(completed, "批量测试提前中断")
	print("BEAT_BATCH_CHECKS=", checks, " FAILURES=", failures)
	quit(1 if failures else 0)
