extends RefCounted

const Beats := preload("res://tools/beat_lab/library.gd")
const Probe := preload("res://tools/beat_lab/pulse_scan.gd")


## 只有扫描完整且至少一首可用于判分时，才用本次结果替换目录拍表。
func build(folder: String) -> Dictionary:
	if not folder.is_empty():
		folder = folder.replace("\\", "/").simplify_path()
	var result := {
		"ok": false, "path": folder.path_join(Beats.CONFIG_NAME), "total": 0,
		"analyzed": 0, "reused": 0, "skipped": 0, "errors": [],
	}
	if folder.is_empty():
		result.errors.append("请选择音乐目录。")
		return result
	var revision := Beats.revision(folder)
	var library := Beats.read_library(folder)
	if library.is_empty():
		result.errors.append("已有拍表无法读取或格式无效，未覆盖原文件。")
		return result
	var paths: Array[String] = []
	_collect(folder, "", paths, result.errors)
	result.total = paths.size()
	if not result.errors.is_empty():
		return result
	if paths.is_empty():
		result.errors.append("目录中没有 MP3、WAV 或 Ogg Vorbis 音源，未写入拍表。")
		return result

	var previous: Dictionary = library.tracks
	var by_sha := {}
	for key in previous:
		var record: Variant = previous[key]
		if not Beats.valid_record(record):
			result.errors.append("%s：已有曲目记录无效，未覆盖原文件。" % key)
			return result
		if not by_sha.has(record.audio_sha256) or record.confirmed:
			by_sha[record.audio_sha256] = record

	var tracks := {}
	for key in paths:
		var record := _track(folder.path_join(key), previous.get(key), by_sha)
		if record.has("error"):
			result.skipped += 1
			result.errors.append("%s：%s" % [key, record.error])
			continue
		if by_sha.has(record.audio_sha256) or record.confirmed:
			result.reused += 1
		else:
			result.analyzed += 1
		tracks[key] = record
		by_sha[record.audio_sha256] = record
	if tracks.is_empty():
		return result

	# 分析可能耗时数分钟。提交前再次核对曲目和音源，避免混入已替换的文件。
	var current: Array[String] = []
	var errors_before: int = result.errors.size()
	_collect(folder, "", current, result.errors)
	if current != paths or errors_before != result.errors.size():
		result.errors.append("分析期间目录内容已改变，请重新生成。")
		return result
	for key in tracks:
		if FileAccess.get_sha256(folder.path_join(key)) != tracks[key].audio_sha256:
			result.errors.append("%s：分析期间音源已改变，请重新生成。" % key)
			return result
	if previous != tracks:
		var error := Beats.save_tracks(folder, tracks, revision)
		if not error.is_empty():
			result.errors.append(error)
			return result
	elif Beats.revision(folder) != revision:
		result.errors.append("分析期间拍表已被修改，请重新生成。")
		return result
	result.ok = true
	return result


func _collect(folder: String, prefix: String, paths: Array[String], errors: Array) -> void:
	var dir := DirAccess.open(folder)
	if dir == null:
		errors.append("无法打开目录 " + folder)
		return
	dir.include_hidden = false
	var absolute := ProjectSettings.globalize_path(dir.get_current_dir())
	for filename in dir.get_files():
		if not filename.begins_with(".") and filename.get_extension().to_lower() in Beats.EXTENSIONS \
				and not dir.is_link(absolute.path_join(filename)):
			paths.append(prefix + filename)
	for subdir in dir.get_directories():
		if not subdir.begins_with(".") and not dir.is_link(absolute.path_join(subdir)):
			_collect(folder.path_join(subdir), prefix + subdir + "/", paths, errors)


func _track(path: String, previous: Variant, by_sha: Dictionary) -> Dictionary:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		return {"error": "音源为空或无法读取。"}
	# 旧记录已逐条校验。先匹配原路径的人工确认，再按内容复用，命中时无需解码。
	var sha := Beats.fingerprint(bytes)
	if previous != null and previous.confirmed and previous.audio_sha256 == sha:
		return previous
	if by_sha.has(sha):
		return by_sha[sha]

	var audio := Beats.decode(path, bytes)
	if audio == null:
		return {"error": "音源解码失败，请检查文件是否为有效的 MP3、WAV 或 Ogg Vorbis。"}
	var duration_us := roundi(audio.get_length() * 1_000_000.0)
	var manual := Beats.legacy(sha, duration_us)
	if not manual.is_empty():
		return manual

	var estimate := Probe.new().analyze(audio)
	if estimate.has("error"):
		return estimate
	if estimate.reliability != "review":
		return {"error": estimate.warning}
	var record := {
		"version": Beats.FORMAT_VERSION, "confirmed": false, "source": "auto",
		"audio_sha256": sha, "duration_us": duration_us, "analysis": estimate,
		"bpm": estimate.bpm, "first_us": estimate.first_us,
		"beats_us": Array(Beats.times(estimate.bpm, estimate.first_us, duration_us)),
	}
	if not Beats.valid_map(record, sha, duration_us):
		return {"error": "自动拍表未通过校验，请人工复核。"}
	return record
