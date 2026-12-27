extends SceneTree

## godot --headless --audio-driver Dummy --script res://tools/xiaopai/check_step_chain.gd
## 从实际角色节点读取动作组和显隐，独立核对触发它的按下或松手记录。
const Actor := preload("res://demo/xiaopai.gd")
const Session := preload("res://demo/skating/play_session.gd")
const RunActor := preload("res://demo/skating/run_actor.gd")
const SCENE := preload("res://demo/xiaopai.tscn")
const GROUPS := [1, 4, 2, 5]
const START := 4_250_000

var actor: Actor
var game: Session
var view: RunActor
var walk: Sprite2D
var flight: Sprite2D
var move: Sprite2D
var base: Sprite2D
var beats := PackedInt64Array()
var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures <= 12:
			push_error("%s（走法 %d，游玩时刻 %d）" % [label, game.mode, game.now_us])


func _at(t: int) -> void:
	var delta := (t - game.now_us) / 1_000_000.0
	game.advance_to(t)
	view.present(delta)
	if game.mode == Actor.Mode.BALLOON:
		_check(view.resting_y - actor.position.y <= 84.001, "飞行跟拍、上划均受高度上限约束")


func _start(flying: bool) -> void:
	if is_instance_valid(actor):
		actor.free()
	actor = SCENE.instantiate()
	actor.scale = Vector2.ONE * 0.47
	root.add_child(actor)
	walk = actor.get_node("WalkBeat")
	flight = actor.get_node("Balloon/Beat")
	game = Session.new()
	actor.position.y = 472.0
	view = RunActor.new(game, actor)
	var initial := Actor.Mode.SCOOTER if flying else Actor.Mode.SKIP
	game.reset(initial, beats, beats[-1] + 2_000_000)
	actor.force_mode(initial)
	move = flight if flying else walk
	base = actor.get_node("Balloon") if flying else actor
	if flying:
		view.follow_score(Actor.Mode.BALLOON)
	_at(4_000_000)
	if flying:
		_check(base.visible and view.resting_y - actor.position.y >= 79.0, "先完成牵绳起飞")
	_auto()


func _edge(t: int, down: bool, jump := false) -> void:
	_at(t)
	var event := InputEventScreenTouch.new()
	event.pressed = down
	event.position = Vector2(180, 462 if jump else 480)
	_check(view.input(event, t, t, t), "游玩区接收触屏输入")


func _tap(t: int, jump := false) -> void:
	_edge(t, true)
	_edge(t + 20_000, false, jump)


func _auto() -> void:
	_check(not walk.is_visible_in_tree() and not flight.is_visible_in_tree()
			and base.is_visible_in_tree() and base.self_modulate.a == 1.0, "交还自主步行或悬浮图层")


func _peak(t: int, group: int) -> void:
	_at(t + 95_000)
	var stride := 12 if move == flight else 24
	_check(move.is_visible_in_tree() and is_zero_approx(base.self_modulate.a),
			"跟拍帧单独显现，原动作不叠图")
	_check(move.frame >= group * stride and move.frame < (group + 1) * stride,
			"预期动作组 %d，实际帧 %d" % [group, move.frame])


func _alternating(flying: bool) -> void:
	_start(flying)
	for i in 8:
		var down := i % 2 == 0
		_edge(beats[i], down)
		var record := game.judge.history[-1]
		_check(record.kind == ("press" if down else "release") and record.song_us == beats[i]
				and game.judge.score == 100 * (i + 1), "按下和长按松开分别命中新拍")
		_peak(beats[i], GROUPS[i % 4])
		_at(beats[i] + 350_000)
		_auto()
	var old := base.frame
	_at(beats[7] + 550_000)
	_check(base.frame != old, "停手后自主动作继续播放")


func _breaks(flying: bool) -> void:
	_start(flying)
	_tap(START)
	for i in 2:
		var t := beats[i]
		# 同拍再点和拍外点都不应让动作倒回起势。
		var extra := t + (70_000 if i == 0 else 150_000)
		_at(extra)
		var before := move.frame
		_edge(extra, true)
		_check(move.is_visible_in_tree() and move.frame == before, "重复或拍外按下不重开动作")
		_edge(extra + 20_000, false)
		_at(t + 350_000)
		_auto()
		_tap(beats[i + 1])
		_peak(beats[i + 1], GROUPS[0])
	_check(game.judge.score == 250, "三个新拍、重复同拍和一次拍外分别结算")
	_tap(beats[4])
	_peak(beats[4], GROUPS[0])


func _pause_and_swipe(flying: bool) -> void:
	_start(flying)
	_tap(START)
	_peak(START, GROUPS[0])
	var pose := [actor.transform, move.frame, move.global_transform]
	game.interrupt()
	await process_frame
	view.present(0.0)
	_check(move.is_visible_in_tree() and pose == [actor.transform, move.frame, move.global_transform],
			"暂停冻结当前帧和角色位置")
	_at(START + 350_000)
	_auto()
	_tap(beats[1], true)
	_at(beats[1] + 150_000)
	_check(game.airborne and not move.is_visible_in_tree(), "同指上划接管跟拍动作")
	_check(game.judge.history.size() == 2 and game.judge.score == 200, "上划不重复判拍")
	_at(beats[1] + 380_000)
	_at(beats[1] + 750_000)
	_auto()


func _spam_and_switch(flying: bool) -> void:
	_start(flying)
	for i in 6:
		var t := START - 150_000 + 65_000 * i
		_tap(t)
		_at(t + 50_000)
		_auto()
		if i == 1:
			_check(actor.get_node("BeatInk").is_visible_in_tree(), "乱点中首拍只闪命中笔触")
	_check(game.judge.history.size() == 6 and game.judge.history[1].delta == 100,
			"乱点中碰巧命中也按实际歌时计分")
	_tap(beats[2])
	_peak(beats[2], GROUPS[0])
	view.follow_score(Actor.Mode.SCOOTER)
	_at(beats[2] + 4_000_000)
	view.follow_score(Actor.Mode.SCOOTER)
	view.present(0.0)
	_check(game.mode == Actor.Mode.SCOOTER and actor.mode == Actor.Mode.SCOOTER
			and not walk.is_visible_in_tree() and not flight.is_visible_in_tree(),
			"正式换走法后没有残留的跟拍帧")


func _run() -> void:
	for bpm in [90, 160]:
		beats.clear()
		for i in 10:
			beats.append(START + roundi(i * 60_000_000.0 / bpm))
		for flying in [false, true]:
			_alternating(flying)
			_breaks(flying)
			await _pause_and_swipe(flying)
			_spam_and_switch(flying)
	actor.free()
	print("STEP_CHAIN_CHECKS=", checks, " FAILURES=", failures)
	quit(1 if failures else 0)
