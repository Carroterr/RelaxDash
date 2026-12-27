extends Node2D

signal finished(score: int)

const Xiaopai := preload("res://demo/xiaopai.gd")
const RunActor := preload("res://demo/skating/run_actor.gd")
const RunClock := preload("res://demo/skating/run_clock.gd")
const QteHint := preload("res://demo/skating/qte_hint.gd")
const SongBeats := preload("res://demo/skating/song_beats.gd")
const Stages := preload("res://demo/skating/score_stages.gd")
const StageHud := preload("res://demo/skating/stage_hud.gd")
const Timeline := preload("res://addons/chirp/runtime/timeline.gd")
const WALK_MODES := {
	"walk.skip": Xiaopai.Mode.SKIP,
	"walk.scooter": Xiaopai.Mode.SCOOTER,
	"walk.skates": Xiaopai.Mode.SKATES,
	"walk.pogo": Xiaopai.Mode.POGO,
}

const START_DELAY_SECONDS := 0.3
const LEAD_US := int((Xiaopai.PREPARE_SECONDS + Xiaopai.CHANGE_SECONDS * 0.5) * 1_000_000)
const RUN_IN_DISTANCE := 64.0
const MARK_SPACING := 64
const MARK_COLOR := Color(0.86, 0.78, 0.69)

@export var run_speed: float = 180.0
@export var jump_speed: float = 360.0
@export var gravity: float = 1000.0
@export var music_event: ChirpEvent

var road_offset := 0.0
var vertical_speed := 0.0
var music_instance: ChirpEventInstance
var start_delay_seconds := START_DELAY_SECONDS
var session := preload("res://demo/skating/play_session.gd").new()
var clock_ticks: Callable = Time.get_ticks_usec
var start_on_skates := false
var song_mode_practice := false
var score_stage := 1
var qte_enabled := false
var ended := false
var song_us := 0
var raw_song_us := 0
var duration_us := 0
var _started := false
var _start_at_ms: int
var _paused_at_ms: int
var _section_times := PackedInt64Array()
var _section_modes: Array[int] = []
var _section_index := -1
var _visual_index := -1
var _origin_us := 0
var _waiting_for_audio := false
var _frozen_head := 0.0
var _clock := RunClock.new()
var _last_idle_us := 0
var _direct_input := false
var _previous_accumulation := true
var _press_samples: Dictionary[Vector2i, Dictionary] = {}

@onready var camera: Camera2D = $RunCamera
@onready var ground: Polygon2D = $RunCamera/Ground
@onready var player: Xiaopai = $Player
@onready var resting_y := player.position.y
@onready var _start_x := player.position.x
@onready var _actor := RunActor.new(session, player)
@onready var _hint: QteHint = $HUD/QteHint
@onready var _stage_hud: StageHud = $HUD/ScoreStage
@onready var _score: Label = $HUD/Score
@onready var _progress: ColorRect = $HUD/Track/Progress


func _ready() -> void:
	# 在 Chirp 更新前核对即将跨过片尾的异常长帧。
	process_priority = -1
	_last_idle_us = Time.get_ticks_usec()
	session.run_speed = run_speed
	session.jump_speed = jump_speed
	session.gravity = gravity
	_stage_hud.present(1, Stages.CAPTIONS[0], 0, 0)
	# 从跑道就绪开始计时，首帧加载耗时不计入准备时间。
	_start_at_ms = Time.get_ticks_msec() + roundi(start_delay_seconds * 1000.0)


func _exit_tree() -> void:
	_set_direct_input(false)
	if music_instance != null:
		music_instance.stop(false)


func pause_run() -> void:
	if ended or not is_physics_processing():
		return
	var ticks: int = clock_ticks.call()
	if _started:
		if _sync(ticks):
			session.update_idle(raw_song_us, _clock.reliable)
			_actor.present(0.0)
			_refresh_lane()
		if ended:
			return
	_paused_at_ms = Time.get_ticks_msec()
	_hint.dismiss()
	_score.hide()
	_stage_hud.hide()
	_set_direct_input(false)
	session.interrupt(raw_song_us, ticks)
	set_physics_process(false)
	set_process_input(false)
	set_process_unhandled_input(false)
	if music_instance != null:
		music_instance.set_paused(true)
		_frozen_head = music_instance.get_timeline_position()


func resume_run(selected_event: ChirpEvent) -> void:
	if ended or is_physics_processing():
		return
	_score.show()
	_stage_hud.visible = not song_mode_practice
	if not _started:
		_start_at_ms += Time.get_ticks_msec() - _paused_at_ms
	if selected_event != music_event:
		if music_instance != null:
			music_instance.stop(false)
		music_event = selected_event
		start_on_skates = false
		# 在开场等待期间切歌时，仍由首个起跑帧启动音乐。
		if _started:
			_start_music()
	elif music_instance != null:
		music_instance.set_paused(false)
	# Chirp 在恢复后的第一次更新前仍保留暂停前的插值起点。
	_waiting_for_audio = true
	if _started:
		_set_direct_input(true)
	set_physics_process(true)
	set_process_input(true)
	set_process_unhandled_input(true)


## Input 的积压开关全局共享。仅本局游玩时关闭，离开时原样归还。
func _set_direct_input(enabled: bool) -> void:
	_press_samples.clear()
	if enabled == _direct_input:
		return
	_direct_input = enabled
	if enabled:
		_previous_accumulation = Input.use_accumulated_input
		Input.use_accumulated_input = false
	else:
		Input.use_accumulated_input = _previous_accumulation


func _contact(event: InputEvent) -> bool:
	return event is InputEventScreenTouch or (event is InputEventMouseButton \
			and event.button_index == MOUSE_BUTTON_LEFT)


func _pointer(event: InputEvent) -> Vector2i:
	return Vector2i(event.device, event.index if event is InputEventScreenTouch else -1)


func _input(event: InputEvent) -> void:
	if not _direct_input or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if _actor.captured(event) or (session.gesture.active and _contact(event) and event.canceled):
		var ticks: int = clock_ticks.call()
		if _sync(ticks):
			_dispatch(event, session.now_us, raw_song_us, ticks, _clock.reliable)
		return
	if not _contact(event):
		return
	var pointer := _pointer(event)
	if not event.pressed or event.canceled:
		_press_samples.erase(pointer)
		return
	if session.gesture.active:
		return
	if _press_samples.has(pointer) and _press_samples[pointer].event == event:
		return
	# 在 GUI 分发前取得初按时刻。按钮消费的事件不会进入 _unhandled_input。
	var ticks: int = clock_ticks.call()
	if _sync(ticks):
		_press_samples[pointer] = {
			"event": event, "time_us": session.now_us, "song_us": raw_song_us,
			"ticks_us": ticks, "reliable": _clock.reliable,
		}
		_discard_sample.call_deferred(pointer, event)


func _discard_sample(pointer: Vector2i, event: InputEvent) -> void:
	if _press_samples.has(pointer) and _press_samples[pointer].event == event:
		_press_samples.erase(pointer)


func _unhandled_input(event: InputEvent) -> void:
	if _press_samples.is_empty() or not _contact(event):
		return
	var pointer := _pointer(event)
	var sample: Dictionary = _press_samples.get(pointer, {})
	if sample.is_empty() or sample.event != event:
		return
	# 先移除再交给动作和画面，避免重入时重复使用同一按下。
	_press_samples.erase(pointer)
	if event.pressed and not event.canceled:
		_dispatch(event, sample.time_us, sample.song_us, sample.ticks_us, sample.reliable)


func _dispatch(event: InputEvent, time_us: int, audible_us: int, ticks: int, can_judge: bool) -> void:
	# 恢复后的首次操作可能先于画面刷新。先让提示读完旧记录，再提交本次操作。
	if qte_enabled and can_judge and not _hint.visible:
		_hint.present(audible_us, session.judge.history, session.held_us())
	if _direct_input and _actor.input(event, time_us, audible_us, ticks, can_judge):
		_follow_score()
		_refresh_lane()
		get_viewport().set_input_as_handled()


func _start_music() -> void:
	_set_direct_input(true)
	# Chirp 编译后的标记已按时间排序，秒和拍两种时间线都能使用。
	_section_times.clear()
	_section_modes.clear()
	_section_index = -1
	_visual_index = -1
	song_us = 0
	duration_us = 0
	var beats := SongBeats.for_event(music_event)
	var playback_event := music_event
	# Chirp 为普通音频创建的事件没有可听时间线。只为有拍表的单轨建立本局副本。
	if not beats.is_empty() and music_event.sheet_mode == ChirpEvent.SheetMode.SIMULTANEOUS:
		playback_event = music_event.duplicate() as ChirpEvent
		playback_event.sheet_mode = ChirpEvent.SheetMode.TIMELINE
	if playback_event != null and playback_event.sheet_mode == ChirpEvent.SheetMode.TIMELINE:
		var timeline := Timeline.new(playback_event)
		duration_us = roundi(timeline.length * 1_000_000)
		for mark in timeline.marks:
			if mark.marker.kind == ChirpMarker.Kind.MARKER and WALK_MODES.has(mark.marker.name):
				_section_times.append(roundi(mark.time * 1_000_000))
				_section_modes.append(WALK_MODES[mark.marker.name])

	var first_skate := _section_modes.find(Xiaopai.Mode.SKATES)
	if start_on_skates:
		song_mode_practice = true
	var offset := _section_times[first_skate] if start_on_skates and first_skate >= 0 else 0
	start_on_skates = false
	_clock = RunClock.new()
	raw_song_us = offset
	song_us = offset
	_section_index = _section_times.bsearch(offset, false) - 1
	_visual_index = _section_index
	var initial := _section_modes[_section_index] if song_mode_practice and _section_index >= 0 else Xiaopai.Mode.SKIP
	_stage_hud.reset()
	_stage_hud.visible = not song_mode_practice
	score_stage = 1
	session.reset(initial, beats, duration_us)
	_hint.reset(beats)
	_waiting_for_audio = true
	player.force_mode(initial)
	player.position.y = resting_y
	_refresh_lane()
	music_instance = Chirp.play_one_shot(playback_event) if playback_event != null else null
	if offset > 0 and music_instance != null:
		music_instance.set_timeline_position(offset / 1_000_000.0)
	_frozen_head = offset / 1_000_000.0


## 同一事件只取一次可听歌时。动作沿独立的单调时间推进，暂停前后重建起点。
func _sync(ticks: int) -> bool:
	var has_timeline := music_instance != null and duration_us > 0
	var stopped := music_instance != null and not music_instance.is_playing()
	if _waiting_for_audio and has_timeline and not stopped:
		if music_instance.get_timeline_position() == _frozen_head:
			return false
	var audible := roundi(music_instance.get_audible_position() * 1_000_000) if has_timeline else 0
	if _waiting_for_audio:
		# 直达轮滑段时，输出缓冲区填满前的读数可能仍属于上个乐段。
		if has_timeline and not stopped and (audible <= 0 or (session.now_us == 0 and audible < song_us)):
			return false
		_waiting_for_audio = false
		_origin_us = ticks - session.now_us
	var time_us := maxi(session.now_us, ticks - _origin_us)
	if not has_timeline:
		audible = time_us
	elif stopped:
		# 混音结束后播放头不再前进，等待已经送到输出缓冲区的尾音。
		audible = maxi(audible, song_us + time_us - session.now_us)
	raw_song_us = audible
	if has_timeline and not stopped:
		song_us = _clock.position(music_instance, raw_song_us, song_us)
	else:
		song_us = audible
	if song_mode_practice:
		_sync_walk_mode(time_us)
	session.advance_to(time_us)
	if stopped and (not has_timeline or song_us >= duration_us):
		_finish(ticks)
		return false
	return not has_timeline or song_us < duration_us


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var gap := (now - _last_idle_us) / 1_000_000.0
	_last_idle_us = now
	if ended or not is_physics_processing() or music_instance == null or duration_us <= 0:
		return
	if _clock.would_cut_tail(music_instance, gap, duration_us / 1_000_000.0):
		music_instance.set_paused(true)
		_release_tail.call_deferred(music_instance)


func _release_tail(instance: ChirpEventInstance) -> void:
	if instance == music_instance and is_physics_processing() and instance.is_playing():
		# 保留正常输入通道。上一帧失效的外推由 RunClock 识别，原曲暂停仍单独等待出声。
		instance.set_paused(false)


func _sync_walk_mode(time_us: int) -> void:
	# 规则只在听到新乐段时切换，防止长帧多算上一段的加速里程。
	var index := _section_times.bsearch(song_us, false) - 1
	if index != _section_index:
		if index > _section_index:
			for i in range(_section_index + 1, index + 1):
				session.advance_to(maxi(session.now_us, time_us - (song_us - _section_times[i])))
				session.set_mode(_section_modes[i])
		else:
			session.set_mode(_section_modes[index] if index >= 0 else Xiaopai.Mode.SKIP)
		_section_index = index

	# 提前收步，让两段动画共用的腾空帧落在听到新乐段的时刻。
	var visual := _section_times.bsearch(song_us + LEAD_US, false) - 1
	if visual == _visual_index:
		return
	_visual_index = visual
	if visual < 0:
		_actor.change(Xiaopai.Mode.SKIP)
	else:
		var until_mark := (_section_times[visual] - song_us) / 1_000_000.0
		_actor.change(_section_modes[visual], until_mark - Xiaopai.CHANGE_SECONDS * 0.5)


func _finish(ticks: int) -> void:
	if ended:
		return
	ended = true
	_set_direct_input(false)
	set_physics_process(false)
	set_process_input(false)
	set_process_unhandled_input(false)
	session.update_idle(raw_song_us, _clock.reliable)
	session.interrupt(raw_song_us, ticks)
	_stage_hud.hide()
	_refresh_lane()
	if music_instance != null:
		music_instance.stop(false)
	finished.emit(session.judge.score)


func _physics_process(delta: float) -> void:
	if ended:
		return
	if not _started:
		if Time.get_ticks_msec() < _start_at_ms:
			return
		_started = true
		_start_music()

	if _sync(clock_ticks.call()):
		session.update_idle(raw_song_us, _clock.reliable)
		_follow_score()
		_actor.present(delta)
		_refresh_lane()


func _follow_score() -> void:
	if not song_mode_practice:
		_actor.follow_score(Stages.MODES[Stages.band(session.judge.score)])


func _refresh_lane() -> void:
	vertical_speed = session.vertical_speed
	var distance_run := session.distance
	player.position.x = _start_x + distance_run
	# 起跑时镜头半速跟进，角色到达跑位后，镜头与角色同速。
	var screen_advance := clampf(distance_run * 0.5, 0.0, RUN_IN_DISTANCE)
	camera.position.x = distance_run - screen_advance
	road_offset = fposmod(camera.position.x, MARK_SPACING)
	_score.text = str(session.judge.score)
	if not song_mode_practice:
		var band := Stages.band(session.judge.score)
		score_stage = Stages.STAGES[band]
		_stage_hud.present(score_stage, Stages.CAPTIONS[band], session.judge.score, session.now_us)
	# 提示与计分使用同一次可听歌时采样，历史只供显示已结算的命中。
	if qte_enabled and not ended and not _waiting_for_audio and _clock.reliable:
		_hint.present(raw_song_us, session.judge.history, session.held_us())
	elif _hint.visible:
		_hint.dismiss()
	_progress.anchor_right = clampf(float(song_us) / duration_us, 0.0, 1.0) if duration_us > 0 else 0.0
	queue_redraw()


func _draw() -> void:
	var mark_y := ground.position.y + 30.0
	var first_mark_x := camera.position.x - road_offset
	for mark_x in range(0, 360 + MARK_SPACING, MARK_SPACING):
		var start := Vector2(first_mark_x + mark_x, mark_y)
		draw_line(start, start + Vector2(24.0, 0.0), MARK_COLOR, 3.0)
