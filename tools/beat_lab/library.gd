extends "res://demo/skating/song_beats.gd"

## 仅用于离线迁移旧版校准结果。运行时只使用曲库中的 beats.json。
const OLD_DIR := "res://demo/skating/beat_maps"
const GRIDS := {
	# あめあがりのうた
	"03b855fa107f1a48af44d87bde2cc26da14f1e992a7ff2fb284be8545748dbc6": [160, 73_000],
	# 223 AM
	"11452a5ac2fe8b725054d1639faecacc09de8707665249cc1c748f9825970a40": [90, 1_000],
	# 週末京都現実逃避
	"9cf2ef9a0b664d07464b05c73c0d639eb70d3024918e0ad7feaac1bc46f56831": [90, 3_000],
}


## 生成与手动校准共用同一解码入口，散列取自音源文件，包含格式头和标签。
static func decode(path: String, bytes: PackedByteArray) -> AudioStream:
	if bytes.is_empty():
		return null
	match path.get_extension().to_lower():
		"mp3":
			return AudioStreamMP3.load_from_buffer(bytes)
		"wav":
			return AudioStreamWAV.load_from_buffer(bytes)
		"ogg":
			return AudioStreamOggVorbis.load_from_buffer(bytes)
	return null


static func fingerprint(bytes: PackedByteArray) -> String:
	var hash_context := HashingContext.new()
	hash_context.start(HashingContext.HASH_SHA256)
	hash_context.update(bytes)
	return hash_context.finish().hex_encode()


static func legacy(sha: String, end_us: int) -> Dictionary:
	var path := OLD_DIR.path_join(sha + ".json")
	if FileAccess.file_exists(path):
		var json := JSON.new()
		if json.parse(FileAccess.get_file_as_string(path)) == OK and json.data is Dictionary:
			var old: Dictionary = json.data
			old.source = "manual"
			if valid_map(old, sha, end_us):
				return old
	if not GRIDS.has(sha):
		return {}
	var preset: Array = GRIDS[sha]
	return {
		"version": FORMAT_VERSION, "confirmed": true, "source": "manual",
		"audio_sha256": sha, "duration_us": end_us, "bpm": preset[0], "first_us": preset[1],
		"beats_us": Array(times(preset[0], preset[1], end_us)),
	}


static func times(bpm: float, first_us: int, end_us: int) -> PackedInt64Array:
	var beats := PackedInt64Array()
	if not is_finite(bpm) or bpm < MIN_BPM or bpm > MAX_BPM or first_us < 0:
		return beats
	var t_us := first_us
	while t_us < end_us:
		beats.append(t_us)
		# 90 BPM 的周期是 2/3 秒。每拍从起点独立计算，避免逐拍取整累积误差。
		t_us = first_us + roundi(beats.size() * 60_000_000.0 / bpm)
	return beats


static func valid_map(value: Variant, sha: String, end_us: int) -> bool:
	return valid_record(value) and value.audio_sha256 == sha and value.duration_us == end_us


## 完整拍表只在离线生成时核验，不为配置中声称的任意时长分配内存。
static func valid_record(value: Variant) -> bool:
	if not playable(value):
		return false
	for i in value.beats_us.size():
		if value.beats_us[i] != value.first_us + roundi(i * 60_000_000.0 / value.bpm):
			return false
	return value.first_us + roundi(value.beats_us.size() * 60_000_000.0 / value.bpm) >= value.duration_us


static func revision(directory: String) -> String:
	var path := directory.path_join(CONFIG_NAME)
	return FileAccess.get_sha256(path) if FileAccess.file_exists(path) else ""


## 两个窗口可能同时生成或校准。只在最后提交时互斥，并核对打开时的版本。
static func save_tracks(directory: String, tracks: Dictionary, expected_revision: String) -> String:
	if tracks.is_empty() or DirAccess.make_dir_recursive_absolute(directory) != OK:
		return "没有可保存的拍表或无法创建目录。"
	var target := directory.path_join(CONFIG_NAME)
	var lock := target + ".lock"
	if DirAccess.make_dir_absolute(lock) != OK:
		return "拍表正在保存或目录不可写，请稍后重试。"
	var error := _commit(directory, target, tracks, expected_revision)
	DirAccess.remove_absolute(lock)
	return error


static func _commit(directory: String, target: String, tracks: Dictionary, expected_revision: String) -> String:
	if read_library(directory).is_empty():
		return "已有拍表格式无效，未覆盖原文件。"
	var tmp := target + ".%d.%d.tmp" % [OS.get_process_id(), Time.get_ticks_usec()]
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		return "无法创建临时拍表，请检查目录权限。"
	var data := {"version": FORMAT_VERSION, "tracks": tracks}
	var content := JSON.stringify(data, "\t", true, true) + "\n"
	file.store_string(content)
	file.close()
	var error := ""
	var json := JSON.new()
	if FileAccess.get_file_as_string(tmp) != content or json.parse(content) != OK:
		error = "临时拍表写入失败，未替换原文件。"
	else:
		for record in json.data.tracks.values():
			if not valid_record(record):
				error = "拍表校验失败，未替换原文件。"
				break
	if error.is_empty():
		if revision(directory) != expected_revision:
			error = "拍表已被其他窗口修改，请重新打开音源。"
		elif DirAccess.rename_absolute(tmp, target) != OK:
			error = "无法保存，请检查目标文件是否可写。"
	if not error.is_empty():
		DirAccess.remove_absolute(tmp)
	return error
