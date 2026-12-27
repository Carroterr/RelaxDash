extends SceneTree

## godot --headless --audio-driver Dummy --script res://tools/xiaopai/check_pogo_wind.gd
## 同一组事件分别送入有角色画面的跑道和不绘制的本局状态，核对特效不会影响判拍或轨迹。
const Actor := preload("res://demo/xiaopai.gd")
const Session := preload("res://demo/skating/play_session.gd")
const RunActor := preload("res://demo/skating/run_actor.gd")
const SCENE := preload("res://demo/xiaopai.tscn")
const START := 200_000

var game := Session.new()
var reference := Session.new()
var actor: Actor
var view: RunActor
var ride: Sprite2D
var back: CanvasItem
var front: CanvasItem
var checks := 0
var failures := 0
var visibility_changes := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures <= 10:
			push_error("%s（走法 %d，时间 %d 微秒）" % [label, game.mode, game.now_us])


func _wind(visible: bool, label: String) -> void:
	_check(back.is_visible_in_tree() == visible and front.is_visible_in_tree() == visible, label)
	if visible:
		_check(ride.visible and ride.frame < 24 and is_zero_approx(actor.self_modulate.a),
				"旋风与带杆整人帧同时出现")


func _compare() -> void:
	_check(game.judge.score == reference.judge.score and game.judge.history == reference.judge.history,
			"显示旋风不影响接触时刻、判定和分数")
	_check(game.pogo.active == reference.pogo.active and game.pogo.turns == reference.pogo.turns
			and game.pogo.height == reference.pogo.height and game.pogo.landing_us == reference.pogo.landing_us
			and game.airborne == reference.airborne and game.height == reference.height,
			"显示旋风不改变转角、起跳或着地")


func _reset(mode: int, beat: int) -> void:
	var chart := PackedInt64Array()
	for index in 9:
		chart.append(START + beat * index)
	for session in [game, reference]:
		session.reset(mode, chart, chart[-1] + 1_000_000)
	actor.force_mode(mode)
	view.present(0.0)
	_wind(false, "开局或切换走法不保留上一圈的风")


func _at(t: int) -> void:
	var dt := (t - game.now_us) / 1_000_000.0
	game.advance_to(t)
	reference.advance_to(t)
	view.present(dt)
	_compare()


func _edge(t: int, down: bool, swipe := false) -> void:
	_at(t)
	var event := InputEventScreenTouch.new()
	event.position = Vector2(180, 462 if swipe else 480)
	event.pressed = down
	_check(view.input(event, t, t, t) and reference.input(event, t, t, t), "两组均接收同一手势")
	_compare()


func _tap(t: int, swipe := false) -> void:
	_edge(t, true)
	_edge(t + 20_000, false, swipe)


func _land() -> void:
	var end := game.pogo.landing_us
	_at(end - 45_000)
	_check(game.pogo.height > 0.0, "风已收束时脚垫尚未接地")
	_wind(false, "贴近地面时两层风都已收起")
	_at(end - 1)
	_check(game.pogo.active and ride.visible, "落地前仍在播放带杆收势")
	_wind(false, "落地前旋风已经收起")
	_at(end)
	_check(not game.pogo.active and actor.position.y == view.resting_y, "按原时刻落地")
	_wind(false, "着地时无风")
	_at(end + 200_000)
	_wind(false, "恢复自主压簧后无风")


func _single(beat: int) -> void:
	_reset(Actor.Mode.POGO, beat)
	_edge(START, true)
	_wind(false, "离地前不提前铺开旋风")
	_edge(START + 20_000, false)
	_at(START + 50_000)
	_wind(true, "上升中途已经带起风线")
	_at(START + 200_000)
	_wind(true, "跳至高处同时显示背后的风与身前的风")
	var pose := [actor.transform, ride.frame, back.get_global_transform(), front.get_global_transform()]
	game.interrupt()
	reference.interrupt()
	for i in 3:
		await process_frame
		view.present(0.0)
		_wind(true, "暂停在空中时保留当前画面")
		_check(pose == [actor.transform, ride.frame, back.get_global_transform(), front.get_global_transform()],
				"冻结游玩时钟后前后两层与角色一起停住")
		_compare()
	_at(START + beat)
	_wind(true, "恢复后接着转动")
	_land()
	_check(game.judge.score == 100 and game.pogo.turns == 1.0, "单拍完整一圈只得分一次")


func _chain(beat: int) -> void:
	_reset(Actor.Mode.POGO, beat)
	_tap(START)
	var deadline := game.pogo.landing_us
	_tap(START + 50_000)
	_tap(START + 150_000)
	_at(START + 200_000)
	_wind(true, "同拍与拍外输入不重开起势")
	_check(game.pogo.landing_us == deadline and game.judge.score == 50, "重复按下不续转，拍外扣分")
	var changes := visibility_changes
	for i in range(1, 5):
		var t := START + beat * i
		_at(t)
		_wind(true, "下一次命中前旋风持续")
		var before := game.pogo.turns
		var frame := ride.frame
		_edge(t, i % 2 == 1)
		_wind(true, "长按起点与松开接力当帧不重置旋风")
		_check(game.pogo_start_us == START and game.pogo.turns == before and ride.frame == frame,
				"连续得分时沿用起转时刻和原有朝向")
		_at(t + 100_000)
		_check(game.pogo.turns > before, "接力后继续正转")
		_wind(true, "连转期间两层风不断开")
	_check(visibility_changes == changes, "连续转圈期间不短暂隐藏再显示")
	_check(game.judge.score == 450 and game.judge.history.size() == 7, "按下和长按松开各自判拍")
	_land()


func _isolation() -> void:
	_reset(Actor.Mode.POGO, 375_000)
	_at(520_000)
	_wind(false, "自主弹跳即使离地也不出风")
	_tap(720_000, true)
	_at(940_000)
	_check(game.airborne and not game.pogo.active, "单独拍外上划只触发原有跳跃")
	_wind(false, "普通上划跳跃无风")
	_reset(Actor.Mode.POGO, 375_000)
	_tap(START)
	_at(START + 200_000)
	_wind(true, "空中换走法前确认两层风可见")
	for mode in [Actor.Mode.SCOOTER, Actor.Mode.SKATES, Actor.Mode.BALLOON, Actor.Mode.SKIP]:
		_reset(mode, 375_000)
		_tap(START)
		_at(START + 90_000)
		if mode == Actor.Mode.SCOOTER:
			_check(ride.visible and ride.frame >= 24, "换车后确实复用了同一图层播放点头")
		_wind(false, "骑车、轮滑、气球和步行命中时不出风")


func _run() -> void:
	actor = SCENE.instantiate()
	actor.scale = Vector2.ONE * 0.47
	root.add_child(actor)
	view = RunActor.new(game, actor)
	ride = actor.get_node("Ride")
	back = ride.get_node_or_null("WindBack")
	front = ride.get_node_or_null("WindFront")
	_check(back != null and front != null, "带杆图层需要两层风")
	if not failures:
		_check(back.z_index < 0 and front.z_index > 0, "两层风分别在角色身后和身前")
		_check(not back.get("foreground") and front.get("foreground"), "前后图层各画不同一半")
		for layer in [back, front]:
			layer.visibility_changed.connect(func(): visibility_changes += 1)
		for beat in [375_000, 666_667]:
			await _single(beat)
			_chain(beat)
		_isolation()
	actor.free()
	print("POGO_WIND_CHECKS=", checks, " FAILURES=", failures)
	quit(1 if failures else 0)
