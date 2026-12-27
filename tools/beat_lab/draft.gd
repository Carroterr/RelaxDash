extends RefCounted

## 每次打开音源创建新的草稿。分析、编辑、试听和命令行输出均不修改正式拍表。
const Scan := preload("res://tools/beat_lab/pulse_scan.gd")
const SongBeats := preload("res://tools/beat_lab/library.gd")

var path: String
var audio: AudioStream
var sha: String
var duration_us: int
var scan := Scan.new()
var estimate: Dictionary
var saved: Dictionary
var bpm: float
var first_us: int
var beats := PackedInt64Array()
var _directory: String
var _key: String
var _revision: String


func open(source: String, directory := "") -> String:
	path = source.replace("\\", "/").simplify_path()
	if path.get_extension().to_lower() not in SongBeats.EXTENSIONS or not FileAccess.file_exists(path):
		return "请选择可读取的 MP3、WAV 或 Ogg Vorbis 文件。"
	_directory = directory if not directory.is_empty() else _library_for(path)
	_key = SongBeats.track_key(path, _directory)
	if _key.is_empty():
		return "音源不在所选曲库目录中。"
	var bytes := FileAccess.get_file_as_bytes(path)
	audio = SongBeats.decode(path, bytes)
	if audio == null:
		return "音频解码失败，请检查音源。"
	sha = SongBeats.fingerprint(bytes)
	bytes = PackedByteArray()
	duration_us = roundi(audio.get_length() * 1_000_000.0)
	refresh_saved()
	estimate = scan.analyze(audio)
	if estimate.has("error"):
		return estimate.error
	var initial := estimate if saved.is_empty() else saved
	edit(initial.bpm, initial.first_us)
	return ""


func edit(new_bpm: float, offset_us: int) -> void:
	bpm = new_bpm
	first_us = offset_us
	beats = SongBeats.times(bpm, first_us, duration_us)


## 工程曲目始终共用一个文件。外部音源优先归入所在目录或上级已有的曲库。
func _library_for(source: String) -> String:
	if not SongBeats.track_key(source).is_empty():
		return SongBeats.MAP_DIR
	var folder := source.get_base_dir()
	while not folder.is_empty():
		if FileAccess.file_exists(folder.path_join(SongBeats.CONFIG_NAME)):
			return folder
		var parent := folder.get_base_dir()
		if parent == folder:
			break
		folder = parent
	return source.get_base_dir()


func map_path() -> String:
	return _directory.path_join(SongBeats.CONFIG_NAME)


func refresh_saved() -> void:
	_revision = SongBeats.revision(_directory)
	var record: Variant = SongBeats.read_tracks(_directory).get(_key)
	saved = record if SongBeats.valid_map(record, sha, duration_us) else {}


func report() -> Dictionary:
	return {
		"version": SongBeats.FORMAT_VERSION, "confirmed": false, "audio_sha256": sha,
		"duration_us": duration_us, "bpm": bpm, "first_us": first_us, "beats_us": Array(beats),
		"analysis": estimate,
	}


## 只由人工确认对话框调用。先检查源文件和原拍表版本，再用同目录的完整文件替换。
func save_confirmed() -> String:
	if audio == null or estimate.is_empty() or estimate.has("error") or beats.size() < 2:
		return "没有可保存的拍表。"
	if not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != sha:
		return "音源已变更，请重新打开并分析。"
	var library := SongBeats.read_library(_directory)
	if library.is_empty():
		return "已有曲库配置无效，未覆盖原文件。"
	var record := report()
	record.confirmed = true
	record.source = "manual"
	library.tracks[_key] = record
	var error := SongBeats.save_tracks(_directory, library.tracks, _revision)
	if error.is_empty():
		refresh_saved()
	return error


## 短拍声只存在内存中，与原音频使用同一播放头和采样时钟，定位时一起跳转。
func preview(with_click: bool) -> AudioStream:
	if not with_click:
		return audio
	var rate := roundi(AudioServer.get_mix_rate())
	var samples := PackedByteArray()
	samples.resize(ceili(audio.get_length() * rate) * 2)
	for time_us in beats:
		var frame := roundi(time_us * rate * 0.000001)
		for i in mini(roundi(0.014 * rate), (samples.size() >> 1) - frame):
			var t := float(i) / rate
			samples.encode_s16(2 * (frame + i), roundi(14500 * exp(-340 * t) * sin(TAU * 1550 * t)))
	var click := AudioStreamWAV.new()
	click.format = AudioStreamWAV.FORMAT_16_BITS
	click.mix_rate = rate
	click.data = samples
	var mix := AudioStreamSynchronized.new()
	mix.stream_count = 2
	mix.set_sync_stream(0, audio)
	mix.set_sync_stream(1, click)
	mix.set_sync_stream_volume(0, -6)
	return mix
