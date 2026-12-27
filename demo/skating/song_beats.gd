extends RefCounted

const MAP_DIR := "res://demo/Music"
const CONFIG_NAME := "beats.json"
const EXTENSIONS := ["mp3", "wav", "ogg"]
const FORMAT_VERSION := 1
const MIN_BPM := 30.0
const MAX_BPM := 320.0


## 开局只按导入流的相对路径查本地配置，播放和输入阶段都不分析波形。
static func for_event(event: ChirpEvent, directory := MAP_DIR) -> PackedInt64Array:
	var beats := PackedInt64Array()
	if event == null or event.instruments.size() != 1 or event.pitch_scale != 1.0:
		return beats
	var track := event.instruments[0]
	if track == null or track.kind != ChirpInstrument.Kind.SOUND or track.streams.size() != 1:
		return beats
	# 更换音源、裁剪、错位或变速后需要重新校对。
	if track.start != 0.0 or track.start_offset != 0.0 or track.random_start_offset != 0.0 \
			or track.length != 0.0 or track.loop or track.pitch_semitones != 0.0 \
			or track.random_pitch_semitones != 0.0 or track.delay != 0.0:
		return beats
	for automation in event.automations + track.automations:
		if automation != null and automation.target == ChirpAutomation.Target.PITCH:
			return beats
	for modulator in event.modulators:
		if modulator != null and modulator.target == ChirpLFO.Target.PITCH:
			return beats
	for marker in event.markers:
		if marker != null and marker.kind not in [ChirpMarker.Kind.MARKER, ChirpMarker.Kind.TEMPO,
				ChirpMarker.Kind.DESTINATION]:
			return beats
	var audio: AudioStream = track.streams[0]
	if audio is AudioStreamMP3 or audio is AudioStreamOggVorbis:
		if audio.loop:
			return beats
	elif audio is AudioStreamWAV:
		if audio.loop_mode != AudioStreamWAV.LOOP_DISABLED:
			return beats
	else:
		return beats
	var key := track_key(audio.resource_path, directory)
	if key.is_empty():
		return beats
	var record: Variant = read_tracks(directory).get(key)
	if not playable(record) or record.duration_us != roundi(audio.get_length() * 1_000_000.0):
		return beats
	return PackedInt64Array(record.beats_us)


static func track_key(path: String, directory := MAP_DIR) -> String:
	if path.is_empty() or directory.is_empty():
		return ""
	var root := ProjectSettings.globalize_path(directory.replace("\\", "/")).simplify_path()
	var file := ProjectSettings.globalize_path(path.replace("\\", "/")).simplify_path()
	var prefix := root.trim_suffix("/") + "/"
	if file.begins_with(prefix) or (OS.get_name() == "Windows" and file.to_lower().begins_with(prefix.to_lower())):
		return file.substr(prefix.length())
	return ""


## 缺失表示可新建的空曲库，损坏返回空字典，供离线工具区分。
static func read_library(directory := MAP_DIR) -> Dictionary:
	var path := directory.path_join(CONFIG_NAME)
	if not FileAccess.file_exists(path):
		return {"version": FORMAT_VERSION, "tracks": {}}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		return {}
	var data: Dictionary = json.data
	if typeof(data.get("version")) not in [TYPE_INT, TYPE_FLOAT] or data.version != FORMAT_VERSION \
			or not data.get("tracks") is Dictionary:
		return {}
	return data


static func read_tracks(directory := MAP_DIR) -> Dictionary:
	return read_library(directory).get("tracks", {})


## 仅接受人工确认或离线扫描通过的条目。缺失、越界或乱序时保留动作，关闭判拍。
static func playable(value: Variant) -> bool:
	if not value is Dictionary or not value.get("confirmed") is bool or not value.get("source") is String \
			or not value.get("audio_sha256") is String or value.audio_sha256.length() != 64 \
			or not value.audio_sha256.is_valid_hex_number(false) or not value.get("beats_us") is Array:
		return false
	if value.confirmed:
		if value.source != "manual":
			return false
	elif value.source != "auto" or not value.get("analysis") is Dictionary \
			or not value.analysis.get("reliability") is String or value.analysis.reliability != "review":
		return false
	for key in ["version", "duration_us", "bpm", "first_us"]:
		if typeof(value.get(key)) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(value[key]):
			return false
	if value.version != FORMAT_VERSION or value.duration_us != floor(value.duration_us) \
			or value.bpm < MIN_BPM or value.bpm > MAX_BPM or value.beats_us.size() < 2:
		return false
	var previous := -1
	for stamp in value.beats_us:
		if typeof(stamp) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(stamp) \
				or stamp != floor(stamp) or stamp <= previous or stamp >= value.duration_us:
			return false
		previous = int(stamp)
	return value.first_us == value.beats_us[0]
