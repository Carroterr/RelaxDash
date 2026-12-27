extends SceneTree

## 在工程根目录运行 godot --headless --audio-driver Dummy --script res://tools/xiaopai/measure_beats.gd。
## 只解码已有的音乐流，按毫秒统计起音强度和低频能量，不保存音频。
const SongBeats := preload("res://demo/skating/song_beats.gd")
const SONGS := [
	"res://demo/Music/Snail's House - あめあがりのうた.tres",
	"res://demo/Music/しゃろう - 223 AM.tres",
	"res://demo/Music/しゃろう - 週末京都現実逃避.tres",
]
var onset := PackedFloat64Array()
var bass := PackedFloat64Array()
var failures := 0


func _decode(audio: AudioStreamMP3) -> void:
	var rate := roundi(AudioServer.get_mix_rate())
	var n := ceili(audio.get_length() * 1000.0)
	var flux := PackedFloat64Array()
	flux.resize(n)
	bass.resize(n)
	bass.fill(0)
	var low := 0.0
	var previous := 0.0
	var alpha := 1.0 - exp(-TAU * 135.0 / rate)
	var playback := audio.instantiate_playback()
	playback.start()
	for second in ceili(audio.get_length()):
		var samples := playback.mix_audio(1.0, rate)
		var frame := 0
		for msec in 1000:
			var index := second * 1000 + msec
			if index >= n:
				break
			var limit := mini(samples.size(), roundi((msec + 1) * rate * 0.001))
			var energy := 0.0
			var high := 0.0
			while frame < limit:
				var sample := (samples[frame].x + samples[frame].y) * 0.5
				low += alpha * (sample - low)
				energy += low * low
				high += absf(sample - previous)
				previous = sample
				frame += 1
			flux[index] = high
			bass[index] = energy
	playback.stop()
	onset.resize(n)
	onset.fill(0)
	for i in range(5, n - 5):
		var rise := 0.0
		for k in 5:
			rise += flux[i + k] - flux[i - k - 1]
		onset[i] = maxf(rise, 0.0)


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


# 仅用波形寻找最强等间隔脉冲，不将其直接当作主拍。
func _fit() -> Vector2i:
	var peaks := PackedInt32Array()
	for t in range(1, onset.size() - 1):
		if onset[t] > 1.0 and onset[t] > onset[t - 1] and onset[t] >= onset[t + 1]:
			peaks.append(t)
	var pulse := 0
	var strength := -1.0
	for bpm in range(70, 201):
		var phase := Vector2.ZERO
		var frequency := TAU * bpm / 60_000.0
		for t in peaks:
			phase += Vector2.from_angle(t * frequency) * onset[t]
		if phase.length() > strength:
			strength = phase.length()
			pulse = bpm
	var period := 60_000.0 / pulse
	var scores := PackedFloat64Array()
	scores.resize(roundi(period))
	for t in onset.size():
		var i := roundi(fposmod(t, period) * scores.size() / period) % scores.size()
		scores[i] += onset[t]
	return Vector2i(pulse, scores.find(Array(scores).max()))


func _strength(beats: PackedInt64Array, shift_ms: float) -> Vector2:
	var energy := 0.0
	var attack := 0.0
	for tick in beats:
		var pos := roundi(tick * 0.001 + shift_ms)
		if pos < 8 or pos + 100 >= bass.size():
			continue
		for i in range(pos, pos + 100):
			energy += bass[i]
		for i in range(pos - 8, pos + 9):
			attack += onset[i]
	return Vector2(attack, energy)


func _segments(song: ChirpEvent) -> Array[Vector2]:
	var length := song.instruments[0].get_length()
	var spans: Array[Vector2] = [
		Vector2(0, 14), Vector2(length * 0.5 - 7, length * 0.5 + 7), Vector2(length - 17, length),
	]
	var skating := -1.0
	for mark in song.markers:
		if mark.kind != ChirpMarker.Kind.MARKER or not mark.name.begins_with("walk."):
			continue
		if skating >= 0:
			spans.append(Vector2(skating, skating + 7))
			spans.append(Vector2(mark.position - 7, mark.position))
			skating = -1.0
		if mark.name == "walk.skates":
			skating = mark.position
	return spans


func _inspect(beats: PackedInt64Array, span: Vector2) -> void:
	var offsets: Array[int] = []
	var max_run := 0
	var run := 0
	var first_peak := -1
	for tick in beats:
		if tick < span.x * 1_000_000 or tick >= span.y * 1_000_000:
			continue
		var pos := roundi(tick * 0.001)
		var best := pos
		for i in range(maxi(0, pos - 25), mini(pos + 26, onset.size())):
			if onset[i] > onset[best]:
				best = i
		if onset[best] >= 0.8:
			if first_peak < 0:
				first_peak = best
			offsets.append(best - pos)
			run += 1
			max_run = maxi(max_run, run)
		else:
			run = 0
	_check(max_run >= 4, "区间内不足连续四个近拍起音")
	if offsets.is_empty():
		return
	offsets.sort()
	var median := (offsets[(offsets.size() - 1) >> 1] + offsets[offsets.size() >> 1]) * 0.5
	print("  %.3f..%.3fs  first=%dms  median=%+.1fms  longest_run=%d" % [
		span.x, span.y, first_peak, median, max_run,
	])
	_check(absf(median) <= 15, "近拍起音中位数偏离")


func _audit(song: ChirpEvent, expected_bpm: int, expected_skates: int) -> void:
	var beats := SongBeats.for_event(song)
	print(song.resource_path, " beats=", beats.size())
	_check(beats.size() > 3, "未知音源或拍表过短")
	if beats.size() <= 3:
		return
	var audio: AudioStreamMP3 = song.instruments[0].streams[0]
	var end_us := roundi(audio.get_length() * 1_000_000)
	print("  first, last, end (us): ", beats[0], " ", beats[-1], " ", end_us)
	for i in beats.size():
		_check(beats[i] == beats[0] + roundi(i * 60_000_000.0 / expected_bpm), "主拍周期异常")
	_check(beats[0] >= 0 and beats[-1] < end_us and beats[0] + roundi(
			beats.size() * 60_000_000.0 / expected_bpm) >= end_us, "拍表未按音频时长截断")
	_decode(audio)
	var fit := _fit()
	var period_ms := (beats[3] - beats[0]) / 3000.0
	var main := _strength(beats, 0.0)
	var half := _strength(beats, period_ms * 0.5)
	print("  pulse=%d/min phase=%dms main/half attack=%.2f bass=%.2f" % [
		fit.x, fit.y, main.x / half.x, main.y / half.y,
	])
	_check(fit.x == (180 if expected_bpm == 90 else 160), "脉冲频率改变")
	_check(absf(fit.y - beats[0] * 0.001) <= 5, "首拍相位偏离")
	_check(main.x > 2 * half.x or main.y > 2 * half.y, "需复核主拍与半拍位置")
	var spans := _segments(song)
	_check(spans.size() == 3 + expected_skates * 2, "轮滑区间数改变")
	for span in spans:
		_inspect(beats, span)
	var shifted := song.duplicate() as ChirpEvent
	shifted.pitch_scale = 1.01
	_check(SongBeats.for_event(shifted).is_empty(), "变速后不应沿用拍表")


# 可选人工复听。只在内存中合成短测试脉冲，原 MP3 和测试拍共用播放头。
func _listen(song_number: int, window: int) -> void:
	if song_number < 1 or song_number > SONGS.size():
		quit(1)
		return
	var song: ChirpEvent = load(SONGS[song_number - 1])
	var spans := _segments(song)
	var beats := SongBeats.for_event(song)
	if beats.is_empty() or window < 1 or window > spans.size():
		quit(1)
		return
	var span := spans[window - 1]
	var audio := song.instruments[0].streams[0]
	var click := AudioStreamWAV.new()
	click.mix_rate = roundi(AudioServer.get_mix_rate())
	click.format = AudioStreamWAV.FORMAT_16_BITS
	var samples := PackedByteArray()
	samples.resize(ceili(audio.get_length() * click.mix_rate) * 2)
	for time_us in beats:
		var frame := roundi(time_us * click.mix_rate * 0.000001)
		for i in mini(400, (samples.size() >> 1) - frame):
			var t := float(i) / click.mix_rate
			samples.encode_s16(2 * (frame + i), roundi(11_000 * exp(-550 * t) * sin(TAU * 1500 * t)))
	click.data = samples
	var mix := AudioStreamSynchronized.new()
	mix.stream_count = 2
	mix.set_sync_stream(0, audio)
	mix.set_sync_stream(1, click)
	mix.set_sync_stream_volume(0, -6)
	var player := AudioStreamPlayer.new()
	root.add_child(player)
	player.stream = mix
	print(song.resource_path, " ", span)
	player.play(span.x)
	await create_timer(span.y - span.x).timeout
	player.stop()
	player.free()
	await create_timer(0.12).timeout
	quit()


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() == 3 and args[0] == "--listen":
		_listen.call_deferred(args[1].to_int(), args[2].to_int())
		return
	_check(SongBeats.for_event(null).is_empty(), "静音预览应无拍表")
	_check(SongBeats.for_event(ChirpEvent.new()).is_empty(), "未知歌曲应无拍表")
	for i in SONGS.size():
		_audit(load(SONGS[i]), [160, 90, 90][i], [3, 2, 3][i])
	print("BEAT_MEASUREMENT_FAILURES=", failures)
	quit(1 if failures else 0)
