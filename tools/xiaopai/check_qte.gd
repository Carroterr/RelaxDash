extends SceneTree

## godot --headless --audio-driver Dummy --script res://tools/xiaopai/check_qte.gd
## 在同一微秒喂给提示和正式判定器，确保显示边界不依赖帧率。
const Hint := preload("res://demo/skating/qte_hint.gd")
const Judge := preload("res://demo/skating/beat_judge.gd")
const Ground := preload("res://demo/skating/skate_ground.gd")
const FIRST := 1_000_000
var _hint := Hint.new()
var _judge := Judge.new()
var _checks := 0
var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error(label)


func _reset(period: int) -> void:
	var beats := PackedInt64Array([FIRST, FIRST + period, FIRST + 2 * period])
	_judge.reset(beats, 4_000_000)
	_hint.reset(beats)


func _show(t: int, held_us := -1) -> void:
	_hint.present(t, _judge.history, held_us)


func _boundary(period: int, error: int) -> void:
	_reset(period)
	var now := FIRST + period + error
	_show(now)
	var lit := _hint._in_window
	var result := _judge.press(now, 123, "touch", 1)
	var original: Array[Dictionary] = _judge.history.duplicate(true)
	_show(now)
	_check(lit == result.accent and lit == (absi(error) <= 90_000),
			"判定与提示边界不符，拍距 %d，偏差 %d" % [period, error])
	_check((_hint._flash_us == now) == (result.delta > 0), "只有实际得分时才闪光")
	_check(original == _judge.history, "显示命中不能改写按下记录")


func _release_boundary(period: int, error: int) -> void:
	_reset(period)
	_judge.press(FIRST, FIRST, "touch", 2)
	_show(FIRST, 0)
	_check(not _hint._release_hit, "按下命中不播放抬手")
	_show(FIRST + period, period)
	_check(_hint._in_window and _hint._flash_us == -1 and _judge.score == 100,
			"按住跨过中间拍只提示，不播放得分")
	var last := FIRST + 2 * period
	var now := last + error
	_show(now, now - FIRST)
	var lit := _hint._in_window
	_check(_hint._release_target_us == (last if error <= Judge.WINDOW_US else -1),
			"松手目标自动移到下一拍，尾拍经过后不再提示")
	var result := _judge.release(now, now, "touch", 2)
	_show(now)
	_check(lit == (result.delta > 0) and lit == (absi(error) <= 90_000),
			"松手窗口偏差 %d，拍距 %d" % [error, period])
	_check(_hint._release_hit == lit and _hint._release_target_us == -1 and _hint._held_us == -1,
			"松手后立即收起连带，只有得分才播放抬手星光")
	_check(_judge.score == (200 if lit else 50) and _judge.history.size() == 2,
			"只按首尾计分，松手拍外扣 50，中途不扣分")
	_hint.dismiss()
	_show(now)
	_check(not _hint._release_hit and _hint._flash_us == -1, "恢复后不重播松手")


func _hold() -> void:
	_reset(375_000)
	var down := FIRST - Ground.HOLD_US
	_judge.press(down, down, "mouse", -1)
	_show(FIRST - 1, Ground.HOLD_US - 1)
	_check(not _hint._in_window and _hint._release_target_us == -1, "蓄力期间不提示提前松开")
	_show(FIRST, Ground.HOLD_US)
	_check(_hint._in_window and _hint._release_target_us == FIRST, "满 220 ms 即可松开")
	_show(FIRST + Judge.WINDOW_US + 1, Ground.HOLD_US + Judge.WINDOW_US + 1)
	_check(not _hint._in_window and _hint._release_target_us == FIRST + 375_000,
			"错过后下一拍继续可用")
	_show(FIRST + 100_000)
	_check(_hint._held_us == -1 and _hint._release_target_us == -1 and not _hint._release_hit,
			"划动或取消立即清除蓄力")
	_show(FIRST + 375_000, 400_000)
	_hint.dismiss()
	_check(_hint._held_us == -1 and _hint._release_target_us == -1, "暂停期间清除按住状态")
	_show(FIRST + 375_000)
	_check(_hint._in_window and _hint._release_target_us == -1, "恢复时回到轻点提示")
	for period in [375_000, 666_667]:
		for error in [-90_001, -90_000, 0, 90_000, 90_001]:
			_release_boundary(period, error)


func _run() -> void:
	root.add_child(_hint)
	_check(_hint.mouse_filter == Control.MOUSE_FILTER_IGNORE, "提示层不得接收触摸")
	_show(FIRST)
	_check(not _hint.visible, "没有拍表时隐藏")
	for period in [187_500, 375_000, 666_667]:
		for error in [-90_001, -90_000, 0, 90_000, 90_001]:
			_boundary(period, error)
	_hold()

	_reset(375_000)
	_show(FIRST - Hint.LOOKAHEAD_US - 1)
	_check(not _hint.visible, "提前量之外保持留白")
	_show(FIRST - Hint.LOOKAHEAD_US)
	_check(_hint.visible and not _hint._in_window, "先出现轨道，再进入判定窗口")
	_judge.press(FIRST, 1, "touch", 1, false)
	_show(FIRST)
	_check(_hint._flash_us == -1, "未判拍时不能显示得分")
	_judge.press(FIRST, 2, "touch", 1)
	_show(FIRST)
	_judge.press(FIRST + 20_000, 3, "touch", 1)
	_show(FIRST + 20_000)
	_check(_hint._flash_us == FIRST and not _hint._in_window, "同拍反复按下不重播提示")
	_hint.dismiss()
	_check(not _hint.visible and _hint._flash_us == -1, "暂停清除闪光")
	_show(FIRST + 20_000)
	_check(_hint.visible and not _hint._in_window and _hint._flash_us == -1, "恢复后不重播")
	_hint.dismiss()
	_judge.press(FIRST + 375_000, 4, "touch", 1)
	_show(FIRST + 375_000)
	_check(not _hint._in_window and _hint._flash_us == -1, "重新开启时不补播已得分的拍点")
	_show(FIRST + 750_000)
	_check(_hint._in_window and _judge.score == 200, "下一拍正常提示，不代替玩家操作")
	_show(2_100_000)
	_check(not _hint.visible, "尾拍退场后隐藏")
	_reset(187_500)
	_judge.press(FIRST + 90_000, 5, "touch", 1)
	_show(FIRST + 90_000)
	_show(FIRST + 97_500)
	_check(_hint._in_window and _hint._flash_us > 0, "快歌的上一次闪光不能遮住下一拍")
	_hint.reset(PackedInt64Array())
	_show(FIRST)
	_check(not _hint.visible and _hint._flash_us == -1, "切到空表清除旧歌状态")
	_hint.free()
	print("QTE_CHECKS=", _checks, " FAILURES=", _failures)
	quit(1 if _failures else 0)
