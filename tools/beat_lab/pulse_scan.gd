extends RefCounted

## 离线分析单个音源。只留下毫秒级包络与起音，不依赖歌名、已确认的拍表或 Chirp 标记。
const MIN_PULSE := 70.0
const MIN_FUNDAMENTAL := 50.0
const MAX_PULSE := 240.0
const MAX_SECONDS := 1200
const NEAR_MS := 20

var envelope := PackedFloat32Array()
var onset := PackedFloat32Array()
var bass := PackedFloat32Array()
var peaks := PackedInt32Array()
var threshold := 0.0
var _weight := 0.0


func analyze(audio: AudioStream) -> Dictionary:
	if audio == null or audio.get_length() < 4.0 or audio.get_length() > MAX_SECONDS:
		return {"error": "请选择 4 秒到 20 分钟的音频。"}
	_decode(audio)
	var maximum := 0.0
	for level in envelope:
		maximum = maxf(level, maximum)
	if maximum < 0.0005:
		return {"error": "音源静音或电平过低，无法识别拍点。"}
	_find_peaks()
	if peaks.size() < 8 or peaks[-1] - peaks[0] < 3000:
		return {"error": "有效起音太少，无法估算稳定的 BPM。"}
	var pulse := _pulse()
	var period := 60000.0 / pulse
	var origin := _phase(period)
	var groups := _alternation(period, origin)
	var bpm := pulse
	var first := origin
	# 交替重音可能来自鼓的低频或高频打击声。可在校准窗口切换主拍层级。
	if pulse >= 110 and absf(groups.contrast) > 0.35:
		bpm *= 0.5
		if groups.contrast < 0:
			first += period
	var coherence := _power(pulse) / _weight
	var evidence := measure_grid(bpm, first)
	var weak: bool = coherence < 0.16 or not evidence.stable or not _varying_level()
	return {
		"bpm": bpm, "first_us": roundi(first * 1000.0), "pulse_bpm": pulse,
		"coherence": coherence, "alternation": groups, "evidence": evidence,
		"reliability": "low" if weak else "review",
		"warning": "可靠性低，节奏较弱或分段不一致。请逐段复核，持续漂移时不要保存。" if weak else
				"固定拍速有波形支持。请试听确认主拍、半速或倍速。",
	}


# 每次最多解码一秒，立体声两路分别取差值绝对值，避免反相抵消。
func _decode(audio: AudioStream) -> void:
	var rate := roundi(AudioServer.get_mix_rate())
	var n := ceili(audio.get_length() * 1000.0)
	var flux := PackedFloat32Array()
	flux.resize(n)
	envelope.resize(n)
	bass.resize(n)
	var low := Vector2.ZERO
	var previous := Vector2.ZERO
	var alpha := 1.0 - exp(-TAU * 135.0 / rate)
	var playback := audio.instantiate_playback()
	playback.start()
	for second in ceili(audio.get_length()):
		var samples := playback.mix_audio(1.0, rate)
		var frame := 0
		for ms in 1000:
			var index := second * 1000 + ms
			if index >= n:
				break
			var limit := mini(samples.size(), roundi((ms + 1) * rate * 0.001))
			var energy := 0.0
			var high := 0.0
			var volume := 0.0
			while frame < limit:
				var sample := samples[frame]
				low += alpha * (sample - low)
				energy += low.length_squared()
				high += absf(sample.x - previous.x) + absf(sample.y - previous.y)
				volume = maxf(volume, sample.length_squared())
				previous = sample
				frame += 1
			flux[index] = high
			bass[index] = energy
			envelope[index] = sqrt(volume * 0.5)
	playback.stop()
	onset.resize(n)
	for i in n:
		var rise := 0.0
		for k in 5:
			if i + k < n:
				rise += flux[i + k]
			if i > k:
				rise -= flux[i - k - 1]
		onset[i] = maxf(0.0, rise)


func _find_peaks() -> void:
	peaks.clear()
	_weight = 0.0
	var local := PackedInt32Array()
	var amplitudes := PackedFloat32Array()
	var start := 0
	while start < onset.size():
		var best := start
		for i in range(start + 1, mini(start + 32, onset.size())):
			if onset[i] >= onset[best]:
				best = i
		if onset[best] > 0.0:
			local.append(best)
			amplitudes.append(onset[best])
		start += 32
	if amplitudes.is_empty():
		return
	amplitudes.sort()
	# 保留每秒约六个强起音，限制长曲的搜索开销。
	var keep := mini(amplitudes.size(), ceili(onset.size() * 0.006))
	threshold = maxf(amplitudes[-keep], amplitudes[-1] * 0.015)
	# 对长曲使用固定种子的随机抽样。等距抽样可能恰好漏掉所有奇数拍。
	var rng := RandomNumberGenerator.new()
	rng.seed = 431
	var remaining := amplitudes.size() - amplitudes.bsearch(threshold)
	for t in local:
		if onset[t] < threshold:
			continue
		if remaining <= 3000 - peaks.size() or rng.randi_range(0, remaining - 1) < 3000 - peaks.size():
			peaks.append(t)
			_weight += onset[t]
		remaining -= 1


# 持续纯音在毫秒分桶后也可能产生周期峰。检查较长时间的音量变化。
func _varying_level() -> bool:
	var level := 0.0
	var total := 0.0
	var squared := 0.0
	var count := 0
	for i in envelope.size():
		level += envelope[i]
		if i % 50 == 49:
			count += 1
			total += level
			squared += level * level
			level = 0.0
	return total > 0 and squared * count > total * total * (1.0 + 0.08 * 0.08)


func _power(bpm: float) -> float:
	var vector := Vector2.ZERO
	var omega := TAU * bpm / 60000.0
	for t in peaks:
		vector += Vector2.from_angle(t * omega) * onset[t]
	return vector.length()


func _pulse() -> float:
	# 相邻试探速度在全曲的相位差不超过约 0.3 周。再缩小步长，保留非整数 BPM。
	var step := minf(0.5, 18000.0 / onset.size())
	var best := MIN_PULSE
	var strength := -1.0
	var trial := best
	while trial <= MAX_PULSE + step:
		var power := _power(trial)
		if power > strength:
			strength = power
			best = trial
		trial += step
	for pass_index in 4:
		trial = best - step
		step *= 0.1
		for i in 21:
			var power := _power(trial)
			if power > strength:
				strength = power
				best = trial
			trial += step
	# 稀疏脉冲在整数倍频率上同样集中。优先解释为能覆盖实际起音的最低频率。
	for divisor in [4.0, 3.0, 2.0]:
		if best / divisor >= MIN_FUNDAMENTAL and _power(best / divisor) >= maxf(0.96 * strength, 0.8 * _weight):
			best /= divisor
			break
	best = _refine_period(60000.0 / best)
	if absf(best - round(best)) < 0.01 and absf(best - round(best)) * onset.size() / best < 8.0:
		best = round(best)
	return snappedf(best, 0.001)


## 用近拍峰的拍号和残差拟合全曲漂移，避免曲头、曲尾的配器变化拉偏拍速。
func _refine_period(period: float) -> float:
	var origin := _phase(period)
	var weight := 0.0
	var sum_x := 0.0
	var sum_y := 0.0
	var sum_xx := 0.0
	var sum_xy := 0.0
	for t in peaks:
		var x := roundf((t - origin) / period)
		var y := t - origin - period * x
		if absf(y) > 15.0:
			continue
		var w := onset[t]
		weight += w
		sum_x += w * x
		sum_y += w * y
		sum_xy += w * x * y
		sum_xx += w * x * x
	var variance := weight * sum_xx - sum_x * sum_x
	if variance > 0.0:
		var slope := (weight * sum_xy - sum_x * sum_y) / variance
		if absf(slope) * onset.size() / period <= 30.0:
			period += slope
	return 60000.0 / period


func _phase(period: float) -> float:
	var histogram := PackedFloat64Array()
	var n := roundi(period)
	histogram.resize(n)
	for t in peaks:
		var center := roundi(fposmod(t, period) * n / period)
		for shift in range(-4, 5):
			histogram[posmod(center + shift, n)] += (5 - absi(shift)) * onset[t]
	var center := histogram.find(Array(histogram).max())
	var origin := center * period / n
	# 近零起音可能被取整到上一周期的末尾。
	return 0.0 if period - origin <= 2.0 else origin


func _alternation(period: float, origin: float) -> Dictionary:
	var attack := Vector2.ZERO
	var energy := Vector2.ZERO
	for i in ceili((onset.size() - origin) / period):
		var t := roundi(origin + i * period)
		for j in range(maxi(t - 10, 0), mini(t + 11, onset.size())):
			attack[i % 2] += onset[j]
		for j in range(t, mini(t + 100, onset.size())):
			energy[i % 2] += bass[j]
	var high := (attack.x - attack.y) / maxf(attack.x + attack.y, 1e-9)
	var low := (energy.x - energy.y) / maxf(energy.x + energy.y, 1e-9)
	return {"attack": high, "bass": low, "contrast": high if absf(high) > absf(low) else low}


## 用户修改草稿后也按同一准则复算。分三段看近拍起音覆盖率，避免只靠一段强鼓点。
func measure_grid(bpm: float, first_ms: float) -> Dictionary:
	var count := Vector3i.ZERO
	var hits := Vector3i.ZERO
	var period := 60000.0 / bpm
	for i in ceili((onset.size() - first_ms) / period):
		var t := roundi(first_ms + i * period)
		var part := mini(2, floori(3.0 * t / onset.size()))
		count[part] += 1
		for j in range(maxi(0, t - NEAR_MS), mini(onset.size(), t + NEAR_MS + 1)):
			if onset[j] >= threshold:
				hits[part] += 1
				break
	var coverage: Array[float] = []
	for i in 3:
		coverage.append(float(hits[i]) / maxi(1, count[i]))
	return {"coverage": coverage, "stable": coverage.min() >= 0.35 and
			(hits.x + hits.y + hits.z) >= 0.55 * (count.x + count.y + count.z)}
