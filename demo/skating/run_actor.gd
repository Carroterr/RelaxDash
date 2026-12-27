extends RefCounted

## 跑道与预览共用的角色显示层。换装图集只影响画面，不能占用玩家的跳跃。
const Session := preload("res://demo/skating/play_session.gd")
const Actor := preload("res://demo/xiaopai.gd")
const BeatInk := preload("res://demo/skating/beat_ink.gd")
const BalloonFlight := preload("res://demo/skating/balloon_flight.gd")

var session: Session
var player: Actor
var resting_y: float
var _ink: BeatInk
var _score_change := false
var _tip_height := 0.0
var _flight := BalloonFlight.new(0)


func _init(play_session: Session, actor: Actor) -> void:
	session = play_session
	player = actor
	resting_y = actor.position.y
	session.stepped.connect(_step)
	session.changed_on_landing.connect(_force_mode)


func _force_mode(target: int) -> void:
	if target == Actor.Mode.BALLOON:
		_flight = BalloonFlight.new(session.now_us)
	player.force_mode(target)


func _step(interval: float) -> void:
	if session.rhythm.quiet or session.mode == Actor.Mode.BALLOON:
		return
	_interrupt_change()
	# 接地和按下发生在同一帧时，先让图集离开空中状态。
	player.advance(0.0)
	player.tap_step(interval)


func _interrupt_change() -> void:
	if player.changing() or player.mode != session.mode:
		player.force_mode(session.mode)


func change(target: int, prepare := Actor.PREPARE_SECONDS) -> void:
	if not session.airborne and not session.gesture.active:
		_score_change = false
		if target == Actor.Mode.BALLOON and player.mode != target:
			_force_mode(target)
		else:
			player.request_mode(target, prepare)


## 每帧只看最新分档。当前手势、空中特技和已起跳的物理过程先执行完。
func follow_score(target: int) -> void:
	# 门槛上最后一次命中照常出招。越过门槛后只等这一圈收势，避免连点锁在旧阶段。
	session.pogo_finishing = session.mode == Actor.Mode.POGO and target != session.mode
	if session.mode == Actor.Mode.BALLOON:
		# 先按上一段方向走到操作时刻，避免把掉分前的一段时间算成降落。
		_flight.advance_to(session.now_us)
	if target == session.mode:
		_flight.descending = false
		return
	if session.gesture.active or session.airborne or session.pogo.active:
		return
	if session.mode == Actor.Mode.BALLOON and _flight.travel > 0.0:
		_flight.descending = true
		return
	session.set_mode(target)
	if target == Actor.Mode.BALLOON or player.mode == Actor.Mode.BALLOON or player.changing():
		player.position.y = resting_y
		_force_mode(target)
	else:
		_score_change = true
		player.request_mode(target, 0.0)


func _present_balloon(stage: int, age_us: int) -> void:
	_flight.advance_to(session.now_us)
	var pulse := Actor.beat_pulse(age_us) if stage > 0 else 0.0
	player.position.y = resting_y - _flight.altitude(session.height, pulse)
	player.show_flight(_flight.travel / BalloonFlight.HANDOFF, _flight.landing_pose, _flight.cycle, stage, age_us)


## 仅跟踪游玩区已经接管的指针。拖到按钮上方也要收到松开和取消。
func captured(event: InputEvent) -> bool:
	if not session.gesture.active or event.device == InputEvent.DEVICE_ID_EMULATION:
		return false
	if event is InputEventScreenDrag or (event is InputEventScreenTouch and not event.pressed):
		return session.gesture.source == "touch" and session.gesture.pointer == event.index
	if event is InputEventMouseMotion or (event is InputEventMouseButton and not event.pressed
			and event.button_index == MOUSE_BUTTON_LEFT):
		return session.gesture.source == "mouse"
	return false


func input(event: InputEvent, time_us: int, song_us: int, ticks_us: int, can_judge := true) -> bool:
	# 取按下前的杆底位置。输入内部可能已经把底图压低，不能拿其高度作为起点。
	var was_spinning := session.pogo.active or session.pogo_jump
	var tip_before := player.pogo_tip_height() if session.mode == Actor.Mode.POGO and not was_spinning else 0.0
	if not session.input(event, time_us, song_us, ticks_us, can_judge):
		return false
	if event is InputEventMouseButton or event is InputEventScreenTouch:
		if event.pressed and not session.rhythm.quiet:
			_interrupt_change()
	if session.airborne or session.pogo_start_us == session.now_us or session.nod_at_us == session.now_us:
		_interrupt_change()
	if session.pogo.active and not was_spinning:
		_tip_height = tip_before
	present(0.0)
	return true


func present(delta: float) -> void:
	player.position.y = resting_y - session.height
	var beat := session.rhythm
	if beat.pulse_at >= 0 and _ink == null:
		_ink = BeatInk.new()
		_ink.name = "BeatInk"
		_ink.z_index = 24
		player.add_child(_ink)
	if _ink != null:
		_ink.show_beat(beat.pulse_stage, session.now_us - beat.pulse_at)
	var age_us := session.now_us - beat.step_at if beat.step_at >= 0 else -1
	if session.mode == Actor.Mode.BALLOON:
		_present_balloon(beat.step_stage, age_us)
		return
	if not player.changing():
		if player.mode != session.mode:
			player.force_mode(session.mode)
		if session.mode == Actor.Mode.SKATES:
			player.show_skates(session.view())
			return
	player.hide_skates()
	# 分数换装不提前预告，缩短衔接时间，保证快歌下一拍能完整回应。
	var rate := 2.5 if _score_change and player.changing() else 1.0
	var spinning := session.pogo.active or session.pogo_jump
	var nod_age := session.now_us - session.nod_at_us
	var nodding := session.nod_at_us >= 0 and nod_age < Actor.NOD_US
	if not spinning and not nodding and player.finish_ride():
		# 长帧也只把实际着地后的时间交给压簧动作。
		delta = minf(delta, maxf(0.0, (session.now_us - session.pogo.landing_us) / 1_000_000.0))
	player.advance(delta * rate, -1.0 if spinning else session.air_progress)
	if spinning:
		# 同指上划只增加起跳高度。沿用当前转角，不追加第二个起跳或第二次判定。
		var takeoff := 1.0 - smoothstep(0.0, 180_000.0, session.now_us - session.pogo_start_us)
		player.position.y = resting_y - maxf(session.pogo.height + _tip_height * takeoff, session.height)
		player.show_pogo(session.pogo.turns, session.pogo.height)
		return
	if nodding:
		player.show_nod(nod_age)
		return
	player.show_walk_beat(beat.step_stage, age_us)
