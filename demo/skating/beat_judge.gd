extends RefCounted

## 一局只在换曲或重开时重置。初按与长按松手各用自己的可听歌时，时间单位为微秒。
const WINDOW_US := 90_000
const POINTS := 100
const MISS_COST := 50
const IDLE_US := 5_000_000
const IDLE_REPEAT_US := 1_000_000
const IDLE_COST := 100

var score := 0
var history: Array[Dictionary] = []
var _press_id := 0
var _duration_us := 0
var _beats := PackedInt64Array()
var _claimed: Dictionary[int, bool] = {}
var _idle_us := 0
var _idle_sample_us := 0
var _idle_reliable := true
var _tie_refund := 0


func reset(beats: PackedInt64Array, duration_us: int) -> void:
	score = 0
	history.clear()
	_press_id = 0
	_claimed.clear()
	_idle_us = 0
	_idle_sample_us = 0
	_idle_reliable = true
	_tie_refund = 0
	_duration_us = duration_us
	_beats.clear()
	var ordered := beats.duplicate()
	ordered.sort()
	for beat in ordered:
		if beat >= 0 and beat < duration_us and (_beats.is_empty() or beat != _beats[-1]):
			_beats.append(beat)


## 若混音时钟暂时不可用，仍按顺序记录原始按下，恢复后不补判。
func press(song_us: int, ticks_us: int, source: String, pointer: int, can_judge := true) -> Dictionary:
	_press_id += 1
	return _judge("press", song_us, ticks_us, source, pointer, can_judge)


## 仅由本局状态在长按结束时调用。松手复用原接触编号，与初按共享每拍一次的得分额度。
func release(song_us: int, ticks_us: int, source: String, pointer: int, can_judge := true) -> Dictionary:
	if history.is_empty():
		return {}
	var head := history[-1]
	if head.kind != "press" or not head.judged or head.source != source or head.pointer != pointer:
		return {}
	return _judge("release", song_us, ticks_us, source, pointer, can_judge)


func _in_song(song_us: int) -> bool:
	return not _beats.is_empty() and song_us >= 0 and song_us < _duration_us


## 表现层只读已命中的局部拍距。最后一拍沿用前一段，不把玩家的早晚差带入动作时长。
func interval_us(index: int) -> int:
	if index < 0 or index >= _beats.size() or _beats.size() < 2:
		return 0
	var next := mini(index + 1, _beats.size() - 1)
	return _beats[next] - _beats[next - 1]


## 只累计连续可信的游玩时间。暂停不推进此时钟，定位音频也不会多算空闲。
## 按住期间及松手当刻都传 held=true。闲置从不写入输入历史。
func update_idle(time_us: int, song_us: int, reliable: bool, held: bool, pressing := false) -> int:
	if time_us < _idle_sample_us:
		return 0
	var elapsed := time_us - _idle_sample_us
	_idle_sample_us = time_us
	if elapsed > 0:
		_tie_refund = 0
	var valid := reliable and _in_song(song_us)
	if valid and _idle_reliable:
		_idle_us += elapsed
	_idle_reliable = valid
	if held or not valid:
		if held:
			_idle_us = 0
		return 0

	# 同一微秒内无论物理帧还是按下先到，输入都优先于刚好到期的那一笔。
	var previous := score
	if pressing:
		score += _tie_refund
		_tie_refund = 0
		_idle_us = maxi(0, _idle_us - 1)
	# 第 5 秒首扣，此后每秒续扣。每笔只消费一秒，保留四秒和未满一秒的余量。
	var overdue := _idle_us - IDLE_US
	if overdue >= 0:
		@warning_ignore("integer_division")
		var periods := 1 + overdue / IDLE_REPEAT_US
		var cost := periods * IDLE_COST
		_idle_us -= periods * IDLE_REPEAT_US
		if not pressing and overdue % IDLE_REPEAT_US == 0:
			_tie_refund = clampi(score - cost + IDLE_COST, 0, IDLE_COST)
		score = maxi(0, score - cost)
	if pressing:
		_idle_us = 0
	return score - previous


func _judge(kind: String, song_us: int, ticks_us: int, source: String, pointer: int, can_judge: bool) -> Dictionary:
	var record := {
		"id": _press_id, "kind": kind, "song_us": song_us, "ticks_us": ticks_us,
		"source": source, "pointer": pointer, "judged": false, "accent": false,
		"beat_index": -1, "beat_us": null, "error_us": null, "delta": 0,
	}
	if can_judge and _in_song(song_us):
		var index := _nearest_index(song_us)
		var beat := _beats[index]
		var error := song_us - beat
		record.judged = true
		record.beat_index = index
		record.beat_us = beat
		record.error_us = error
		record.accent = absi(error) <= WINDOW_US
		# 重复踩拍仍有重音，不能将这一击转给相邻的未命中拍。
		if not record.accent:
			record.delta = -mini(score, MISS_COST)
		elif not _claimed.has(beat):
			_claimed[beat] = true
			record.delta = POINTS
		score += record.delta
	history.append(record)
	return record


func _nearest_index(song_us: int) -> int:
	var index := _beats.bsearch(song_us)
	if index == _beats.size():
		return index - 1
	if index > 0 and song_us - _beats[index - 1] <= _beats[index] - song_us:
		return index - 1
	return index
