extends SceneTree

## 运行 godot --headless --audio-driver Dummy --script res://tools/xiaopai/check_score.gd。
## 本检查只重放按下。动作结果、输入门控和各种帧率另由 check_skating.gd 覆盖。
const Judge := preload("res://demo/skating/beat_judge.gd")
const SongBeats := preload("res://demo/skating/song_beats.gd")
const SONGS := [
	["res://demo/Music/Snail's House - あめあがりのうた.tres", 73_000, 160, 421],
	["res://demo/Music/しゃろう - 223 AM.tres", 1_000, 90, 295],
	["res://demo/Music/しゃろう - 週末京都現実逃避.tres", 3_000, 90, 377],
]
const DURATION_US := 8_500_000
const ROUNDS := {
	# 按下毫秒、原时刻的得分序号、整体延后 250 毫秒的得分序号。序号从 1 开始。
	"A1": [[3640, 4000], [2], []],
	"A2": [[3400, 4000], [2], []],
	"B1": [[3260, 3440, 3640, 4000], [2, 4], [1]],
	"B2": [[2980, 3160, 3360, 4000], [1, 4], [2]],
	"C1": [[3520, 3700, 4000], [1, 3], [2]],
	"C2": [[3280, 3460, 4000], [2, 3], [1]],
	"D1": [[3520, 3700, 4000], [1, 3], [2]],
	"D2": [[3680, 3860, 4000], [3], [1]],
}

var judge := Judge.new()
var beats := PackedInt64Array()
var checks := 0
var failures := 0


func _check(ok: bool, detail: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(detail)


func _rounds() -> void:
	for name in ROUNDS:
		var row: Array = ROUNDS[name]
		for shift in [0, 250]:
			var awarded: Array = row[1 if shift == 0 else 2]
			for source in ["mouse", "touch"]:
				var pointer := -1 if source == "mouse" else 3
				judge.reset(beats, DURATION_US)
				var expected_score := 0
				for i in row[0].size():
					var song_us: int = (row[0][i] + shift) * 1000
					# 同一可听歌时，事件时钟起点和间隔可以不同。
					var ticks_us: int = 12_345_678 + (song_us if source == "mouse" else i * 234_567)
					var record := judge.press(song_us, ticks_us, source, pointer)
					_check(record.id == i + 1 and record.song_us == song_us and record.ticks_us == ticks_us,
							name + " 原始输入")
					_check(record.source == source and record.pointer == pointer and record.judged,
							name + " 来源与指针")
					var hit := awarded.has(i + 1)
					var change := 100 if hit else -mini(expected_score, 50)
					expected_score += change
					_check(record.accent == hit and record.delta == change,
							"%s +%d 第 %d 次按下" % [name, shift, i + 1])
				_check(judge.history.size() == row[0].size() and judge.score == expected_score, name)


func _boundaries() -> void:
	for error in [-91_000, -90_001, -90_000, 0, 90_000, 90_001, 91_000]:
		judge.reset(beats, DURATION_US)
		judge.press(500_000, 0, "mouse", -1)
		var record := judge.press(4_000_000 + error, 1, "touch", 0)
		_check(record.beat_us == 4_000_000 and record.error_us == error, "E8 保留有符号误差")
		_check(record.delta == (100 if absi(error) <= 90_000 else -50), "E8 判定边界 %d" % error)
	judge.reset(beats, DURATION_US)
	for song_us in [3_910_000, 4_000_000, 4_090_000, 4_500_000]:
		var record := judge.press(song_us, song_us, "mouse", -1)
		_check(record.accent and record.delta == (100 if record.id in [1, 4] else 0), "E8 重音与分数")
	_check(judge.score == 200, "E8 同拍只加一次")

	# 人为缩短相邻拍的间距，令两拍的判定窗口相交。
	var dense := PackedInt64Array([200_000, 100_000, 100_000, 300_000, -1])
	judge.reset(dense, 300_000)
	_check(dense[0] == 200_000 and judge.score == 0 and judge.history.is_empty(), "新局清零且保留输入表")
	_check(judge.press(1, 1, "mouse", -1).beat_us == 100_000, "排除负时间和越界主拍")
	var tie := judge.press(150_000, 2, "mouse", -1)
	_check(tie.beat_us == 100_000 and tie.delta == 100, "等距选早拍，拍外不占用")
	var repeat := judge.press(150_000, 5_000_002, "touch", 3)
	_check(repeat.accent and repeat.delta == 0, "暂停后同拍不转给相邻拍")
	_check(judge.press(150_001, 5_000_003, "touch", 3).delta == 100, "过中点一微秒即取下一拍")
	_check(judge.press(299_999, 5_000_004, "touch", 3).beat_us == 200_000, "末拍之后")
	_check(not judge.press(300_000, 5_000_005, "touch", 3).judged, "曲终不判拍")
	judge.reset(dense, 300_000)
	_check(judge.press(100_000, 10, "mouse", -1).delta == 100, "重开清除命中记录")


func _stalled_clock() -> void:
	judge.reset(beats, DURATION_US)
	judge.press(3_500_000, 8_500_000, "mouse", -1)
	var stalled := judge.press(4_000_000, 9_000_000, "touch", 3, false)
	_check(stalled.id == 2 and stalled.source == "touch" and stalled.pointer == 3, "停滞期保留序号和来源")
	_check(stalled.song_us == 4_000_000 and stalled.ticks_us == 9_000_000, "停滞期保留两个原始时刻")
	_check(not stalled.judged and not stalled.accent and stalled.delta == 0, "停滞期无判定、重音或增分")
	_check(stalled.beat_us == null and stalled.error_us == null and judge.score == 100, "停滞不影响累计分数")
	var resumed := judge.press(4_000_000, 10_000_000, "touch", 3, true)
	_check(resumed.id == 3 and resumed.delta == 100 and judge.score == 200, "恢复后可正常命中同一拍")
	_check(not judge.history[1].judged and judge.history[1].delta == 0, "恢复后不补判停滞期输入")
	judge.press(4_010_000, 11_000_000, "mouse", -1, false)
	_check(judge.press(4_020_000, 12_000_000, "mouse", -1).delta == 0, "再次停滞不清除已命中主拍")


func _real_grids() -> void:
	for row in SONGS:
		var song: ChirpEvent = load(row[0])
		var end_us := roundi(song.instruments[0].get_length() * 1_000_000)
		var grid := SongBeats.for_event(song)
		_check(grid.size() == row[3], "校对版本和主拍数 " + song.resource_path)
		judge.reset(grid, end_us)
		var last := -1
		var expected_score := 0
		for i in grid.size():
			# 以整数分数独立复核三曲拍表，避免复用实现中的浮点取整公式。
			@warning_ignore("integer_division")
			var expected: int = row[1] + (i * 375_000 if row[2] == 160 else (2_000_000 * i + 1) / 3)
			_check(grid[i] == expected, "主拍 %d" % i)
			if i > 0:
				@warning_ignore("integer_division")
				var mid := (last + expected) / 2
				# 等分点及之后一微秒分属不同主拍，两者都不能把半拍当作主拍。
				for t in [mid, mid + 1]:
					var half := judge.press(t, t, "mouse", -1)
					var cost := mini(50, expected_score)
					expected_score -= cost
					_check(half.beat_us == (last if t == mid else expected)
							and not half.accent and half.delta == -cost, "半拍边界 %d" % t)
			var claimed := false
			for offset in [-90_001, -90_000, 0, 90_000, 90_001]:
				var t: int = expected + offset
				if t < 0 or t >= end_us:
					continue
				var hit := judge.press(t, t, "touch", 2)
				_check(hit.beat_us == expected and hit.error_us == offset
						and hit.accent == (absi(offset) <= 90_000), "最近主拍与微秒边界 %d" % t)
				var on_beat := absi(offset) <= 90_000
				var change := (0 if claimed else 100) if on_beat else -mini(50, expected_score)
				expected_score += change
				_check(hit.delta == change, "命中、同拍重复与窗口外扣分 %d" % t)
				claimed = claimed or on_beat
			last = expected
		_check(judge.score == expected_score, "全曲净分 " + song.resource_path)
		_check(not judge.press(end_us, end_us, "touch", 2).judged, "音频结束不占用邻拍")


func _initialize() -> void:
	for i in range(1, 17):
		beats.append(i * 500_000)
	_rounds()
	_boundaries()
	_stalled_clock()
	_real_grids()
	for duration in [0, DURATION_US]:
		judge.reset(PackedInt64Array(), duration)
		for beat in beats:
			var record := judge.press(beat, beat, "mouse", -1)
			_check(not record.judged and not record.accent and record.delta == 0, "E12 无表不判拍")
			_check(record.beat_us == null and record.error_us == null, "E12 未判拍保留空目标")
		_check(judge.score == 0 and judge.history.size() == beats.size(), "E12 仅留原始按下")
	print("SCORE_CHECKS=", checks, " FAILURES=", failures)
	quit(1 if failures else 0)
