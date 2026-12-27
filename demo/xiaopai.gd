extends Sprite2D

## 外部用跑道的物理时钟推进动画，暂停时不用单独暂停播放器。
enum Mode { SKIP, SCOOTER, SKATES, POGO, BALLOON }

const SkatePose := preload("res://demo/skating/skate_pose.gd")
const PogoWind := preload("res://demo/skating/pogo_wind.gd")
# 欢跳与轮滑各有两次交替落脚，车把起伏和弹簧回弹各占一整圈。
const STEPS_PER_CYCLE := [2, 1, 2, 1]
const AUTO_STEP_SECONDS := [0.4, 1.2, 0.6, 0.8]
const TAP_ACCENT_SECONDS := 0.14
# 四次重音依次前探、收肩、深探、回身。以脚底为原点，两只车轮始终贴地。
const WALK_BEAT_US := 168_000
const WALK_LEAN_DEGREES := [4.5, -4.8, 6.1, -6.6]
const BEAT_POSE_US := 280_000
const FLIGHT_PHASES := 12
# 非轮滑的画面可以跟到半拍。更快的点按仍照常判拍，不补播积压的步子。
const FAST_WALK_SECONDS := 0.1875
const WALK_ACCELERATION := 1.0 / (FAST_WALK_SECONDS * TAP_ACCENT_SECONDS)
const PREPARE_SECONDS := 0.20
const CHANGE_SECONDS := 0.64
const LAND_SECONDS := 0.16
const MODE_FRAMES := 48
const CYCLE_FRAMES := 24
const NOD_US := 300_000
const SPIN_START := 192
const SPIN_FRAMES := 24
const FOOT_OFFSET := -249.0
const FRAME_EPSILON := 0.00001

@export var use_skeleton := false
var mode := Mode.SKIP
var _step_phase := 0.0
var _tap_age := INF
var _tap_period := 0.0
var _last_foot := -1
# 单位分别是目标秒数与当前每秒步数。它们只驱动非轮滑图集。
var _walk_period := 0.0
var _walk_rate := 0.0
var _next := -1
var _prepare := 0.0
var _destination := Mode.SKIP
var _change := -1.0
var _landing := -1.0
var _airborne := false
var _launch_height := 0.0
var _launch_frame := 0
var _skate_pose: SkatePose
@onready var _normal_scale_y := scale.y
@onready var _normal_skew := skew
@onready var _walk_beat: Sprite2D = $WalkBeat
@onready var _balloon: Sprite2D = $Balloon
@onready var _balloon_beat: Sprite2D = $Balloon/Beat
@onready var _ride: Sprite2D = $Ride
@onready var _wind_back: PogoWind = $Ride/WindBack
@onready var _wind_front: PogoWind = $Ride/WindFront


## 按当前步相或摆腿相位选整人帧。两种姿势各有轻、中、强三档，第三、四拍才用强档。
static func beat_pulse(age_us: int) -> float:
	return smoothstep(0.0, 90_000.0, age_us) - smoothstep(110_000.0, BEAT_POSE_US, age_us)


func _beat_row(stage: int, pulse: float) -> int:
	var peak := 2 if stage <= 2 else 3
	return (stage - 1) % 2 * 3 + roundi(pulse * (peak - 1))


## 跟拍时脚下循环照常推进，力度收完后从同一相位接回基础帧。
func show_walk_beat(stage: int, age_us: int) -> void:
	if stage < 1 or stage > 4 or age_us < 0 or age_us >= BEAT_POSE_US \
			or mode != Mode.SKIP or _airborne or _landing >= 0.0 or changing() or frame >= CYCLE_FRAMES:
		_clear_walk_beat()
		return
	_walk_beat.frame = _beat_row(stage, beat_pulse(age_us)) * CYCLE_FRAMES + frame
	_walk_beat.show()
	self_modulate.a = 0.0
	var t := float(age_us) / WALK_BEAT_US
	var drive := smoothstep(0.0, 0.35, t) - smoothstep(0.35, 0.89, t)
	var rebound := smoothstep(0.46, 0.79, t) - smoothstep(0.79, 1.0, t)
	var lean := deg_to_rad(WALK_LEAN_DEGREES[stage - 1])
	skew = _normal_skew + lean * (drive - rebound * 0.14)


func _clear_walk_beat() -> void:
	if _walk_beat.visible:
		_walk_beat.hide()
		self_modulate.a = 1.0
		skew = _normal_skew


func show_skates(view: Dictionary) -> void:
	_clear_walk_beat()
	_ride.hide()
	if _skate_pose == null:
		_skate_pose = SkatePose.new()
		_skate_pose.name = "SkatePose"
		add_child(_skate_pose)
	# 换装仍使用基础图集。轮滑时只显示所选画法，并保留下一次收步的步态相位。
	self_modulate.a = 0.0
	scale.y = _normal_scale_y
	mode = Mode.SKATES
	_step_phase = view.get("phase", _step_phase)
	_skate_pose.visible = true
	_skate_pose.use_skeleton = use_skeleton
	_skate_pose.present(view)


func hide_skates() -> void:
	if _skate_pose != null and _skate_pose.visible:
		_skate_pose.visible = false
		_skate_pose.clear_transition()
	self_modulate.a = 1.0


func changing() -> bool:
	return _next >= 0 or _change >= 0.0


func force_mode(target: int) -> void:
	if target < 0 or target >= Mode.size():
		return
	_clear_walk_beat()
	hide_skates()
	_ride.hide()
	mode = target as Mode
	_destination = mode
	_next = -1
	_prepare = 0.0
	_change = -1.0
	_landing = -1.0
	_airborne = false
	_tap_age = INF
	_tap_period = 0.0
	_walk_period = 0.0
	_walk_rate = 0.0
	_last_foot = -1
	_step_phase = 0.0
	offset.y = FOOT_OFFSET
	scale.y = _normal_scale_y
	_balloon.visible = mode == Mode.BALLOON
	_balloon_beat.hide()
	_balloon.self_modulate.a = 1.0
	if _balloon.visible:
		self_modulate.a = 0.0
		_balloon.frame = 0
		_balloon.rotation = 0.0
	else:
		_show_step()


## 飞行使用独立的整人图集，含绳结、气球与悬空的双脚。播放进度由跑道提供。
func show_flight(handoff: float, landing: bool, cycle: float, stage: int, age_us: int) -> void:
	# 前后各 12 帧接车，中央 24 帧循环。车轮着地时不做跟拍倾斜。
	var playing := stage > 0 and age_us >= 0 and age_us < BEAT_POSE_US and handoff >= 1.0
	var pulse := beat_pulse(age_us) if playing else 0.0
	_balloon_beat.visible = playing
	_balloon.self_modulate.a = 0.0 if playing else 1.0
	if handoff < 1.0:
		var step := mini(11, floori(handoff * 12.0 + FRAME_EPSILON))
		_balloon.frame = 47 - step if landing else step
	else:
		_balloon.frame = 12 + roundi(cycle * CYCLE_FRAMES) % CYCLE_FRAMES
	if playing:
		var phase := roundi(cycle * FLIGHT_PHASES) % FLIGHT_PHASES
		_balloon_beat.frame = _beat_row(stage, pulse) * FLIGHT_PHASES + phase
	_balloon.rotation = (0.02 if stage % 2 == 0 else -0.02) * pulse * smoothstep(1.0, 1.25, handoff)


func _show_ride(index: int, turns := 0.0, wind_strength := 0.0) -> void:
	_clear_walk_beat()
	scale.y = _normal_scale_y
	self_modulate.a = 0.0
	_ride.frame = index
	_wind_back.present(turns, wind_strength)
	_wind_front.present(turns, wind_strength)
	_ride.show()


func pogo_tip_height() -> float:
	# 自主弹跳的高度已经画在底图里。读取当前帧的杆底位置，从这里接起转圈。
	var index := frame - Mode.POGO * MODE_FRAMES
	if index < 0 or index >= CYCLE_FRAMES or _ride.visible:
		return 0.0
	var t := clampf((float(index) / CYCLE_FRAMES - 0.31) / 0.69, 0.0, 1.0)
	return 33.0 * 0.75 * scale.y * 4.0 * t * (1.0 - t)


func show_pogo(turns: float, height: float) -> void:
	# 风线按连续转角移动，离开地面后展开，连转经过下一拍时保持展开。
	_show_ride(roundi(turns * CYCLE_FRAMES) % CYCLE_FRAMES, turns, smoothstep(9.0, 43.0, height))


func show_nod(age_us: int) -> void:
	# 第 31 帧低头，第 40 帧抬头回弹，第 47 帧接回车身中立姿势。
	var progress := clampf(float(age_us) / NOD_US, 0.0, 1.0)
	_show_ride(CYCLE_FRAMES + maxi(1, roundi(progress * (CYCLE_FRAMES - 1))))


func finish_ride() -> bool:
	if not _ride.visible:
		return false
	_ride.hide()
	self_modulate.a = 1.0
	# 落地从接触帧开始压簧，避免切回底图时跳到自主弹跳的半空。
	if _ride.frame < CYCLE_FRAMES and not changing() and not _airborne:
		_step_phase = 0.0
		_walk_rate = 0.0
		_walk_period = 0.0
		_show_step()
		return true
	return false


func tap_step(interval: float) -> void:
	if mode == Mode.BALLOON:
		return
	# 记录真实落步和支撑脚。画面保留当前姿势，按最新间隔调整速度。
	var first := interval > 1.0 and _tap_age >= 1.0
	_tap_period = clampf(interval, 0.20, 1.0) if interval <= 1.0 else 0.0
	_tap_age = 0.0
	if _change >= 0.0 or _airborne:
		return
	_landing = -1.0
	var steps: int = STEPS_PER_CYCLE[mode]
	if _last_foot >= 0 and _tap_period > 0.0:
		_last_foot = (_last_foot + 1) % steps
	else:
		_last_foot = roundi(_step_phase) % steps
	if mode == Mode.SKATES:
		_step_phase = _last_foot
	else:
		_walk_period = maxf(interval, FAST_WALK_SECONDS) if _tap_period > 0.0 else 0.0
	_show_step()
	if first or mode == Mode.SKATES:
		scale.y = _normal_scale_y * 0.96


func request_mode(target: int, prepare_seconds := PREPARE_SECONDS) -> void:
	if target == Mode.BALLOON or mode == Mode.BALLOON:
		force_mode(target)
		return
	# 衔接期间再次点选，只改下一次目的地，保留当前已经出现的道具。
	if target >= 0 and target < Mode.size():
		var current := _destination if _change >= 0.0 else mode
		_next = target if target != current else -1
		if _next >= 0:
			_clear_walk_beat()
		_prepare = clampf(prepare_seconds, 0.0, PREPARE_SECONDS)


func advance(delta: float, air_progress: float = -1.0) -> void:
	if mode == Mode.BALLOON:
		return
	if _tap_age < TAP_ACCENT_SECONDS:
		var release := minf((_tap_age + delta) / TAP_ACCENT_SECONDS, 1.0)
		var squash := _normal_scale_y * (1.0 - 0.04 * (1.0 - release) ** 2)
		# 连续点按从上一次回弹的位置开始，零时长的输入刷新不会反复压低身体。
		scale.y = squash if mode == Mode.SKATES else move_toward(scale.y, squash, _normal_scale_y * 0.4 * delta)
	_tap_age += delta
	_prepare = maxf(0.0, _prepare - delta)
	if air_progress >= 0.0:
		if not _airborne:
			_begin_jump()
		_show_jump(air_progress)
		return
	if _airborne:
		_airborne = false
		_landing = 0.0
		offset.y = FOOT_OFFSET
		_step_phase = 0.0
		_last_foot = -1
		_walk_rate = 0.0
		_walk_period = 0.0
	if _landing >= 0.0:
		frame = mode * MODE_FRAMES + 40 + mini(int(4 * _landing / LAND_SECONDS), 3)
		_landing += delta
		if _landing >= LAND_SECONDS:
			_landing = -1.0
		return

	if _change < 0.0:
		if _next < 0:
			var period: float = AUTO_STEP_SECONDS[mode]
			var target := _tap_period if mode == Mode.SKATES else _walk_period
			if target > 0.0:
				# 停手后留出下一次按拍的时间，再平滑交回自动步频。
				var fade_start := _tap_period * 1.4
				period = lerpf(target, period, smoothstep(fade_start, fade_start + 0.35, _tap_age))
			var stride := delta / period if mode == Mode.SKATES else _walk_stride(delta, period)
			_step_phase = fposmod(_step_phase + stride, STEPS_PER_CYCLE[mode])
			_show_step()
			return
		if _prepare > FRAME_EPSILON:
			# 让当前脚在换装小跳前落地，不必等满一整个循环。
			_step_phase = lerpf(_step_phase, ceilf(_step_phase), delta / (_prepare + delta))
			_show_step()
			return
		_destination = _next as Mode
		_next = -1
		_change = 0.0

	# 各走法的离开段与进入段在同一个腾空姿态相接。
	var step := mini(15, floori(16 * _change / CHANGE_SECONDS + FRAME_EPSILON))
	if step < 8:
		frame = mode * MODE_FRAMES + 24 + step
	else:
		frame = _destination * MODE_FRAMES + 24 + step
	_change += delta
	if _change >= CHANGE_SECONDS:
		_finish_change()


func _walk_stride(delta: float, period: float) -> float:
	if _walk_rate == 0.0:
		_walk_rate = 1.0 / AUTO_STEP_SECONDS[mode]
	# 加减速段按平均步频积分，到达目标后的余量按新步频推进。
	var old_rate := _walk_rate
	_walk_rate = move_toward(old_rate, 1.0 / period, WALK_ACCELERATION * delta)
	var ramp := absf(_walk_rate - old_rate) / WALK_ACCELERATION
	return _walk_rate * delta + (old_rate - _walk_rate) * 0.5 * ramp


func _show_step() -> void:
	var progress: float = _step_phase / STEPS_PER_CYCLE[mode]
	frame = mode * MODE_FRAMES + floori(CYCLE_FRAMES * progress + FRAME_EPSILON) % CYCLE_FRAMES


func _finish_change() -> void:
	mode = _destination
	if _next == mode:
		_next = -1
	_change = -1.0
	_step_phase = 0.0
	_last_foot = -1
	_walk_rate = 0.0
	_walk_period = 0.0


func _begin_jump() -> void:
	_clear_walk_beat()
	_airborne = true
	_landing = -1.0
	_launch_frame = frame
	_launch_height = 0.0
	if _change >= 0.0:
		# 衔接小跳不占用物理起跳。保留已经抬起的高度，再平滑并入大跳。
		var half := _change / CHANGE_SECONDS * 2.0
		var lift := clampf((1.0 - absf(half - 1.0) - 0.31) / 0.69, 0.0, 1.0)
		_launch_height = 49.0 * 0.75 * lift * (2.0 - lift)
		if half >= 1.0:
			_finish_change()
		else:
			if _next < 0:
				_next = _destination
			elif _next == mode:
				_next = -1
			_change = -1.0


func _show_jump(progress: float) -> void:
	# 由竖直速度得到的飞行进度决定转角，改变重力后仍然刚好转一圈。
	var index := clampi(int(progress * 32), 0, 31)
	if index == 0:
		frame = _launch_frame
	elif index < 4:
		frame = mode * MODE_FRAMES + 44 + index
		offset.y = FOOT_OFFSET - _launch_height * (1.0 - index * 0.25)
	elif index < 4 + SPIN_FRAMES:
		frame = SPIN_START + index - 4
		offset.y = FOOT_OFFSET
	else:
		frame = mode * MODE_FRAMES + 44 + 31 - index
