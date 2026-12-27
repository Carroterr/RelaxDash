extends RefCounted

## 跑道与无音乐预览共用一局的输入和运动。时间均为整数微秒。
## 场景负责在每次输入时取可听歌时。动作只使用扣除暂停的游玩时间。
const Actor := preload("res://demo/xiaopai.gd")
const StepInput := preload("res://demo/step_input.gd")
const Gesture := preload("res://demo/skating/play_gesture.gd")
const Ground := preload("res://demo/skating/skate_ground.gd")
const Air := preload("res://demo/skating/skate_air.gd")
const BeatJudge := preload("res://demo/skating/beat_judge.gd")
const BeatSteps := preload("res://demo/skating/beat_steps.gd")
const PogoSpin := preload("res://demo/skating/pogo_spin.gd")
const Stages := preload("res://demo/skating/score_stages.gd")

signal stepped(interval: float)
signal changed_on_landing(target: int)

var gesture := Gesture.new()
var ground := Ground.new()
var air := Air.new()
var judge := BeatJudge.new()
var rhythm := BeatSteps.new()
var pogo := PogoSpin.new()
var pogo_finishing := false
var pogo_jump := false
var pogo_start_us := -1
var nod_at_us := -1
var preview_rides := false
var mode := Actor.Mode.SKIP
var target_mode := Actor.Mode.SKIP
var now_us := 0
var distance := 0.0
var airborne := false
var height := 0.0
var vertical_speed := 0.0
var air_progress := -1.0
var run_speed := 180.0
var jump_speed := 360.0
var gravity := 1000.0
var actions: Array[Dictionary] = []
var contacts: Array[Dictionary] = []

var _taps := StepInput.new()
var _launch_us := 0
var _legacy_land_us := 0
var _accent := false
var _failure := ""
var _press_id := 0
var _hold_start_us := -1
var _soft_press_us := -1


func reset(initial: int, beats: PackedInt64Array, duration_us: int) -> void:
	now_us = 0
	mode = initial as Actor.Mode
	target_mode = mode
	distance = 0.0
	airborne = false
	height = 0.0
	vertical_speed = 0.0
	air_progress = -1.0
	_failure = ""
	_press_id = 0
	_hold_start_us = -1
	_soft_press_us = -1
	_accent = false
	contacts.clear()
	actions.clear()
	gesture.reset()
	_taps.reset()
	ground.reset(0)
	air = Air.new()
	judge.reset(beats, duration_us)
	_reset_ride()
	rhythm.clear()
	rhythm.enabled = not beats.is_empty()


## 分数或练习标记决定目标。换装会清空连招，已触发的命中笔触仍播放到结束。
func set_mode(target: int) -> void:
	target_mode = target as Actor.Mode
	if airborne or mode == target:
		return
	mode = target_mode
	_reset_ride()
	gesture.consume()
	rhythm.clear(true)
	_taps.reset()
	ground.reset(now_us)
	_failure = ""
	_soft_press_us = -1


func interrupt(song_us := -1, ticks_us := -1) -> void:
	if gesture.active:
		judge.update_idle(now_us, song_us, true, true)
	_hold_start_us = -1
	_soft_press_us = -1
	# 暂停时打断下一拍的派生资格，已经显示的脚步和摆腿保持在当前帧。
	if mode == Actor.Mode.SKIP or mode == Actor.Mode.BALLOON:
		rhythm.break_chain()
	else:
		rhythm.clear()
	if gesture.active and ticks_us >= 0:
		_record_contact("cancel", song_us, ticks_us)
	if airborne:
		_note(air.cancel(now_us))
	else:
		ground.cancel(now_us)
	gesture.reset()
	_taps.reset()


func advance_to(time_us: int) -> void:
	if time_us < now_us:
		return
	pogo.advance_to(time_us)
	if airborne:
		var skating := mode == Actor.Mode.SKATES
		var landing: int = air.land_us if skating else _legacy_land_us
		var end_us := mini(time_us, landing)
		distance += (180.0 if skating else run_speed) * (end_us - now_us) / 1_000_000.0
		now_us = end_us
		if skating:
			_note(air.advance_to(now_us))
			height = air.height_at(now_us)
			vertical_speed = air.vertical_speed_at(now_us)
		else:
			var elapsed := (now_us - _launch_us) / 1_000_000.0
			vertical_speed = gravity * elapsed - jump_speed
			height = elapsed * (jump_speed - gravity * elapsed * 0.5)
			air_progress = float(now_us - _launch_us) / (_legacy_land_us - _launch_us)
		if time_us < landing:
			return
		_land()
	if mode == Actor.Mode.SKATES:
		distance += ground.advance_to(time_us)
		if ground.action == "crouch" and rhythm.step_at >= 0:
			rhythm.clear()
	else:
		distance += run_speed * (time_us - now_us) / 1_000_000.0
	now_us = time_us


func _land() -> void:
	pogo_jump = false
	airborne = false
	height = 0.0
	vertical_speed = 0.0
	air_progress = -1.0
	gesture.consume()
	if mode != target_mode:
		set_mode(target_mode)
		_note({"action": "change", "mode": mode})
		changed_on_landing.emit(mode)
	elif mode == Actor.Mode.SKATES:
		var kind := air.landing()
		_failure = air.action if kind == "wobble" else ""
		ground.land(now_us, kind, air.accent)
		_note({"action": kind, "landing": true})


## 由接触决定持有资格。落地、换装和动作切换不改变已按住的时长。
func held_us() -> int:
	return now_us - _hold_start_us if _hold_start_us >= 0 else -1


## 由跑道在时钟同步后的游玩帧调用。动画采样和查找走法标记不参与结算。
func update_idle(song_us: int, reliable := true) -> int:
	return judge.update_idle(now_us, song_us, reliable, gesture.active)


func _reset_ride() -> void:
	pogo.reset()
	pogo_start_us = -1
	pogo_finishing = false
	pogo_jump = false
	nod_at_us = -1


## 按下和长按松开共用判拍结果。松手能接下一招，但不会再触发一次落步或起跳。
func _respond(result: Dictionary) -> void:
	if result.is_empty():
		return
	if mode == Actor.Mode.SKATES and result.kind == "release":
		# 压轮、加速和收步仍按真实接触推进。松开踩中新拍时补上同拍的命中笔触。
		if result.delta > 0:
			rhythm.pulse_at = now_us
			rhythm.pulse_stage = 1
		return
	var preview := preview_rides and mode != Actor.Mode.SKATES and not rhythm.enabled
	rhythm.respond(result, now_us, not airborne or mode == Actor.Mode.BALLOON, preview)
	if result.delta <= 0 and not preview:
		return
	if mode == Actor.Mode.SCOOTER:
		if not airborne:
			nod_at_us = now_us
	elif mode == Actor.Mode.POGO and (not airborne or pogo_jump):
		# 还没落地就把失分挣回来时，用这次有效命中立即接回原来的转角。
		if pogo_finishing and Stages.MODES[Stages.band(judge.score)] != Actor.Mode.POGO:
			return
		if not pogo.active:
			pogo_start_us = now_us
		pogo.hit(now_us, judge.interval_us(result.beat_index))


## 在场景分派前已排除按钮、暂停、未出声及曲终。预览传空拍表。
func input(event: InputEvent, time_us: int, song_us: int, ticks_us: int, can_judge := true) -> bool:
	advance_to(time_us)
	var context := "legacy_air" if airborne else "legacy"
	if mode == Actor.Mode.SKATES:
		context = "air" if airborne else "ground"
	var command := gesture.read(event, now_us, context)
	# 水平拖动等未必触发动作，但越线后即使回到原处也不再是长按。
	if gesture.dragged:
		_hold_start_us = -1
	if command.is_empty():
		return false
	# 只有初按建立新接触。长按尾部独立判拍，仍属于同一次接触。
	if command == "press":
		_soft_press_us = -1
		judge.update_idle(time_us, song_us, can_judge, false, true)
		var result := judge.press(song_us, ticks_us, gesture.source, gesture.pointer, can_judge)
		_press_id = result.id
		_hold_start_us = time_us if result.judged else -1
		_accent = result.accent
		_respond(result)
	elif not gesture.active:
		judge.update_idle(time_us, song_us, can_judge, true)
		if command in ["release", "end"] and _hold_start_us >= 0 and time_us - _hold_start_us >= Ground.HOLD_US:
			_respond(judge.release(song_us, ticks_us, gesture.source, gesture.pointer, can_judge))
		_hold_start_us = -1
	_record_contact("release" if command == "end" else command, song_us, ticks_us)
	match command:
		"press":
			if mode != Actor.Mode.SKATES:
				# 密点仅略过本次落步，不影响上面的判拍和后续同指上划。
				if not airborne and _taps.read_accepted(event, now_us):
					stepped.emit(_taps.interval)
			elif airborne:
				_note(air.press(now_us, _accent))
			elif ground.press(now_us, _accent):
				_note({"action": ground.action})
			else:
				# 密点保留短反馈，即使按下和松开同帧也不会错过。主步相和重音不变。
				_soft_press_us = now_us
			if mode == Actor.Mode.SKATES and not airborne:
				rhythm.skate_step(now_us, ground.foot, ground.action)
		"up":
			_launch()
		"down":
			_note(air.dive(now_us))
			vertical_speed = air.vertical_speed_at(now_us)
		"reject":
			# 明确错向只撤掉本次未决意图，不能在 100 毫秒边界反而确认点按。
			air.cancel()
		"release":
			if mode == Actor.Mode.SKATES:
				if airborne:
					_note(air.release(now_us))
				else:
					ground.release(now_us)
		"cancel":
			_soft_press_us = -1
			rhythm.clear()
			if airborne:
				air.cancel()
			else:
				ground.cancel(now_us)
			_taps.reset()
	# 松手也可能是唯一越线事件。补齐接触记录，不再执行一次松手动作。
	if not gesture.active and command in ["up", "down", "reject"]:
		_record_contact("release", song_us, ticks_us)
	return true


func _launch() -> void:
	_soft_press_us = -1
	nod_at_us = -1
	pogo_jump = pogo.active
	rhythm.clear(true)
	airborne = true
	if mode == Actor.Mode.SKATES:
		var jump := ground.launch(now_us)
		air.launch(now_us, jump, _accent)
		vertical_speed = air.vertical_speed_at(now_us)
		_note({"action": jump, "launch": true})
	else:
		_taps.reset()
		_launch_us = now_us
		_legacy_land_us = now_us + roundi(2_000_000.0 * jump_speed / gravity)
		vertical_speed = -jump_speed
		air_progress = 0.0


func _record_contact(command: String, song_us: int, ticks_us: int) -> void:
	contacts.append({
		"id": _press_id, "kind": command, "time_us": now_us,
		"song_us": song_us, "ticks_us": ticks_us,
		"seq": contacts.size() + 1, "source": gesture.source, "pointer": gesture.pointer,
	})


func _note(entry: Dictionary) -> void:
	if entry.is_empty():
		return
	entry.id = _press_id
	if not entry.has("at_us"):
		entry.at_us = now_us
	actions.append(entry)


func view() -> Dictionary:
	var data := air.view(now_us) if airborne else ground.view(now_us)
	data.airborne = airborne
	data.now_us = now_us
	data.height = height
	data.distance = distance
	data.foot = ground.foot
	data.failure = _failure if data.action == "wobble" else ""
	data.soft_us = now_us - _soft_press_us if _soft_press_us >= 0 else -1
	data.soft_accent = _soft_press_us >= 0 and _accent
	if not airborne and mode == Actor.Mode.SKATES:
		rhythm.write_view(data, now_us)
	return data
