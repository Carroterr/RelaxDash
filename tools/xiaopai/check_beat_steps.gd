extends SceneTree

## 跟歌轮滑验收。记录动作资格与实际显示的整人画稿，分开检查两套结果。
const Session := preload("res://demo/skating/play_session.gd")
const Presenter := preload("res://demo/skating/run_actor.gd")
const Player := preload("res://demo/xiaopai.gd")
const Pose := preload("res://demo/skating/skate_pose.gd")
const Scene := preload("res://demo/xiaopai.tscn")
const SongBeats := preload("res://demo/skating/song_beats.gd")
const Songs := [
	"res://demo/Music/Snail's House - あめあがりのうた.tres",
	"res://demo/Music/しゃろう - 223 AM.tres",
	"res://demo/Music/しゃろう - 週末京都現実逃避.tres",
]
const EXPECTED := ["push", "cross", "sweep", "flourish"]
const GRID := [1000, 1375, 1750, 2125, 2500, 2875]
var _session := Session.new()
var _player: Player
var _actor: Presenter
var _pose: Pose
var _checks := 0
var _failures := 0


func _initialize() -> void:
	call_deferred("_test")


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		if _failures <= 12:
			push_error("%s @ %d" % [label, _session.now_us])


func _start(beats := PackedInt64Array()) -> void:
	if beats.is_empty():
		for ms in GRID:
			beats.append(ms * 1000)
	_session.reset(Player.Mode.SKATES, beats, 260_000_000)
	_player.force_mode(Player.Mode.SKATES)
	_actor.present(0)
	_pose = _player.get_node("SkatePose")
	_check(_pose.animation == &"g.auto" and _session.rhythm.streak == 0, "开局重置")


func _at(t: int) -> void:
	_session.advance_to(t)
	_actor.present(0)


func _event(t: int, pressed: bool, offset := 0, judge := true) -> void:
	var e := InputEventScreenTouch.new()
	e.pressed = pressed
	e.position = Vector2(180, 420 + offset)
	_check(_actor.input(e, t, t, 9_000_000 + t, judge), "触摸未接收")


func _tap(t: int, stage: int, offset := 0, judge := true) -> void:
	var count := _session.judge.history.size()
	_event(t, true, 0, judge)
	_check(_session.judge.history.size() == count + 1 and _session.judge.history[-1].song_us == t,
		"每次初按只记一次原始歌时")
	if stage > 0:
		var key := "g.%s.%d.hit" % [EXPECTED[stage - 1], _session.ground.foot]
		_check(_pose.animation == key and _pose.frame_index == 0, "未在本次按下切入 " + key)
		_check(_pose.has_art() and _pose.texture != null, "实机使用整人帧动画")
		_check(_actor._ink.visible and _actor._ink._stage == stage
			and _session.rhythm.pulse_at == t, "本次命中立即显示独立重音")
	_event(t + 20_000, false, offset)
	_check(_session.judge.history.size() == count + 1, "松手不重判")


func _songs() -> void:
	for song in Songs.size():
		var beats := SongBeats.for_event(load(Songs[song]))
		_start(beats)
		var first := [40, 36, 70][song] as int
		for i in 8:
			var t := beats[first + i]
			var stage := i % 4 + 1
			_tap(t, stage)
			var actual := "cross" if i > 0 and song == 0 else "push"
			_check(_session.ground.action == actual, "派生不改变真实落步")
			var early := _pose.texture
			_at(t + 104_000)
			_check(_pose.texture != early and _pose.animation.begins_with("g." + EXPECTED[stage - 1] + "."),
				"每拍独立发力，慢歌不被 140 毫秒的地面动作截断")
			_at(t + 365_000)
			_check(_pose.animation == &"g.auto" and not _actor._ink.visible, "收势后不滞留")
		_check(_session.judge.score == 800 and _session.rhythm.streak == 8, "两轮四拍只计 800 分")


func _breaks() -> void:
	_start()
	for i in 5:
		_tap((GRID[i] + (90 if i % 2 == 0 else -90)) * 1000, i % 4 + 1)
	_check(_session.judge.score == 500, "E21 窗口两端交替")
	for at in [1425, 1560, -1]:
		_start()
		_tap(1_000_000, 1)
		_tap(1_375_000, 2)
		if at > 0:
			_tap(at * 1000, 0)
			var record: Dictionary = _session.judge.history.back()
			_check(_session.rhythm.streak == 0 and _session.rhythm.step_at == 1_375_000
				and record.accent == (at == 1425) and record.delta == (0 if at == 1425 else -50),
				"重复和拍外不能重播，只有拍外扣分")
			_tap(1_750_000, 1)
			_tap(2_125_000, 2)
		else:
			_tap(2_125_000, 1)
			_tap(2_500_000, 2)
		_check(_session.judge.score == (350 if at == 1560 else 400), "E22 拍外扣 50 分，同拍重复和漏拍不扣")
	for at in [852_000, 832_000]:
		_start()
		_tap(at, 0)
		_tap(1_000_000, 1 if at == 832_000 else 0)
		_check(_session.rhythm.step_at == (1_000_000 if at == 832_000 else at)
			and _session.rhythm.pulse_at == 1_000_000 and _actor._ink.visible, "E24 保留命中反馈")
		_tap(1_375_000, 2)
		_check(_session.judge.score == 200, "乱点接回主拍")
	_start()
	_tap(1_000_000, 1)
	_tap(1_375_000, 0, 0, false)
	_tap(1_750_000, 1)
	_session.interrupt()
	_tap(2_125_000, 1)
	_session.set_mode(Player.Mode.POGO)
	_session.set_mode(Player.Mode.SKATES)
	_tap(2_500_000, 1)
	_check(_session.judge.score == 400, "时钟断开、暂停和换装清连拍，保留分数")


func _mash() -> void:
	var beats := PackedInt64Array()
	for i in 16:
		beats.append(i * 375_000)
	_start(beats)
	for i in 41:
		var t := 303_000 + i * 100_000
		_at(t)
		var before := _pose.texture
		_event(t, true)
		if i > 0:
			_check(before == _pose.texture and _session.rhythm.quiet, "E23 连点沿用正在播放的整人帧")
		if _session.judge.history[-1].delta > 0:
			_check(_actor._ink.visible and _session.rhythm.pulse_at == t, "乱点碰到新拍也有笔触")
		_event(t + 20_000, false)
		if i >= 2:
			var elapsed := t + 20_000 - 303_000
			var frame := posmod(_session.rhythm.step_foot * 600_000 + elapsed, 1_200_000) / 40_000
			_check(_pose.animation == &"g.auto" and _pose.frame_index == frame, "自主滑行时钟未被乱点重置")
	_check(_session.judge.score == 50 and _session.judge.history.size() == 41, "E23 新拍 11 次、重复 9 次、拍外 21 次")
	_at(5_500_000)
	_check(not _actor._ink.visible and not _session.airborne and _pose.animation == &"g.auto", "停手无积压动作")


func _priority() -> void:
	# 人工加密主拍。间隔小于 100 毫秒时仍逐次出招，实际迈步继续按物理间隔判断。
	_start(PackedInt64Array([0, 60_000, 120_000, 180_000]))
	for i in 4:
		_tap(i * 60_000, i + 1)
	_check(_session.actions.size() == 2 and _session.judge.score == 400, "快拍不能改物理或吞重音")
	for gap in [375_000, 666_667]:
		_start(PackedInt64Array([0, gap, 2 * gap, 3 * gap]))
		_tap(0, 1)
		_tap(gap, 2)
		_tap(2 * gap, 3, -16)
		_check(_session.airborne and _session.air.action == ("cross" if gap == 375_000 else "straight"),
			"上划只看按下时的起跳资格")
		_tap(3 * gap, 0)
		_check(_session.rhythm.streak == 0 and _actor._ink.visible and _pose.animation.begins_with("a."),
			"空中踩拍有笔触，保留真实特技")
	_start()
	_tap(1_000_000, 1)
	_tap(1_375_000, 2)
	_event(1_750_000, true)
	_at(1_970_000)
	_check(_session.ground.action == "crouch" and _pose.animation.begins_with("g.crouch.")
		and _session.rhythm.streak == 0, "长按压低优先")
	_event(1_990_000, false, -16)
	_check(_session.air.action == "high" and _session.judge.score == 300, "同指高跳不重判")
	_start()
	_tap(1_000_000, 1)
	_event(1_115_000, true)
	_at(1_274_000)
	_check(_pose.animation == &"g.auto", "密点稍慢松手不会闪一下压低")
	_at(1_335_000)
	_check(_session.ground.action == "crouch" and _pose.animation.begins_with("g.crouch."), "密点同指长按仍生效")
	_event(1_345_000, false, -16)
	_check(_session.air.action == "high", "密点同指长按后仍能高跳")


func _test() -> void:
	_player = Scene.instantiate()
	root.add_child(_player)
	_actor = Presenter.new(_session, _player)
	_songs()
	_breaks()
	_mash()
	_priority()
	_player.free()
	print("BEAT_STEP_CHECKS=", _checks, " FAILURES=", _failures)
	quit(1 if _failures else 0)
