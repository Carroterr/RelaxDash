extends Sprite2D

## 帧动画与骨骼共用选招、时间轴与动作快照。切换画法不能重置动作。
const Rig := preload("res://demo/skating/skate_rig.gd")
const Air := preload("res://demo/skating/skate_air.gd")
const Ground := preload("res://demo/skating/skate_ground.gd")
# 拍外交叉步到 168 毫秒才完成上身换重心。此前的连点仍然判拍、判接招，只合并腿部演出。
const CROSS_TRANSFER_US := preload("res://demo/skating/beat_steps.gd").TRANSFER_US
const GROUND_FEET := ["push", "cross", "sweep", "flourish", "crouch", "coast", "save", "arc", "boost"]
const AIR_FEET := ["cross", "scissors"]
const WAVE_ACTIONS := ["spin", "scissors", "kick", "dive", "save"]
const TUCK_START_US := 140_000
const MIN_TRICK_US := {"spin": 160_000, "scissors": 115_000, "kick": 100_000}

# 在进入跑道前加载整人帧，第一下踩拍不临时解码图集。
const FRAMES: SpriteFrames = preload("res://assets/characters/skating/frames.tres")
var rig: Rig
var use_skeleton := false

var animation: StringName = &""
var frame_index := -1
var _touch_frame := -1
var _now_us := -1
var _remaining_us := -1
var _cross_start := -1
var _cross_foot := 0
var _cross_accent := false
var _auto_offset := 0.0


func _init() -> void:
	centered = false
	offset = Vector2(-120, -249)


func clear_transition() -> void:
	_now_us = -1
	_cross_start = -1
	_auto_offset = 0.0
	if rig != null:
		rig.reset_motion()
	animation = &""
	frame_index = -1
	texture = null
	_touch(-1, false)


func present(view: Dictionary) -> void:
	var action: String = view.get("action", "auto")
	var age_us: int = view.get("age_us", 0)
	var accent: bool = view.get("accent", false)
	var foot: int = view.get("foot", 0)
	var now_us: int = view.get("now_us", -1)
	if now_us < _now_us:
		clear_transition()
	_now_us = now_us
	_remaining_us = view.get("remaining_us", -1)
	var airborne: bool = view.get("airborne", false)
	# 密点按住略久就松手时，避免插入一两帧压低。满 220 毫秒照常加速。
	var tuck_at := Ground.HOLD_US if view.get("beat_quiet", false) else TUCK_START_US
	if not airborne and view.has("beat_step") and action in ["auto", "push", "cross"] \
			and view.get("hold_us", -1) < tuck_at:
		_beat_step(view)
		return
	if action != "auto" or airborne:
		_auto_offset = 0.0
	elif _cross_start >= 0:
		# 合并过的最后一步可能提前收尾，也可能和逻辑支撑脚相反。接回自主步频时保留已画出的步相。
		var lead := now_us - age_us - _cross_start - Ground.DURATION_US.cross
		if lead >= 0:
			_auto_offset = _cross_foot - foot + float(lead) / Ground.AUTO_STEP_US
	if action != "cross" or airborne:
		_cross_start = -1
	if not airborne:
		var touch: int = view.get("soft_us", -1)
		var hit: bool = view.get("soft_accent", false)
		if action == "cross" and _now_us >= 0:
			var started := _now_us - age_us
			var elapsed := started - _cross_start
			# 用按下时间识别同一步，不能等保护时间结束后再把早到的点击补播一次。
			if _cross_start < 0 or elapsed >= CROSS_TRANSFER_US:
				_cross_foot = foot if _cross_start < 0 else 1 - _cross_foot
				_cross_start = started
				_cross_accent = accent
			elif started > _cross_start and touch < 0:
				touch = age_us
				hit = accent
			age_us = _now_us - _cross_start
			foot = _cross_foot
			accent = _cross_accent
		_touch(touch, hit)
		# 蹬出结束便开始压低。正式加速时不退回入姿第一帧，密点转长按也从该指按下算。
		var hold_us: int = view.get("hold_us", -1)
		if hold_us >= TUCK_START_US:
			action = "crouch"
			age_us = hold_us - TUCK_START_US
			foot = view.get("hold_foot", foot)
			accent = view.get("hold_accent", accent)
		elif action == "cross" and _cross_start >= 0 and age_us >= Ground.DURATION_US.cross:
			# 最后一个点被合并时，表演先于接招窗口收尾，让自主步态继续向前。
			_select(&"g.auto", foot * Ground.AUTO_STEP_US + age_us - Ground.DURATION_US.cross)
			return
		if action == "auto":
			var phase := fposmod(view.get("phase", 0.0) + _auto_offset, 2.0)
			_select(&"g.auto", roundi(phase * Ground.AUTO_STEP_US))
			return
		if action == "crouch" and age_us >= 100_000:
			age_us = 100_000 + (age_us - 100_000) % 400_000
		var key := "g." + action
		if action in GROUND_FEET:
			key += "." + str(foot)
		elif action == "wobble":
			key += "." + view.get("failure", "spin")
		_select(key + (".hit" if accent else ".free"), age_us)
		return

	# 不提前转身或伸腿。未决期间继续当前动作，原画有摆臂时只替换同时刻的手势。
	var intent: String = view.get("pending_intent", "")
	var pending: bool = view.get("pending", not intent.is_empty())
	var failed: bool = view.get("failed", false)
	var key := ("a.fail." if failed else "a.") + action
	var touch_us := -1
	if not failed and action in WAVE_ACTIONS:
		if pending:
			key = _wave_prefix(view.pending_us, intent == "wave" and view.pending_accent) + key
		else:
			key = _wave_prefix(view.get("wave_us", -1), view.get("wave_accent", false)) + key
	elif not failed and pending:
		touch_us = view.pending_us
	_touch(touch_us, view.get("pending_accent", false))
	if not failed and action in AIR_FEET:
		key += "." + str(foot)
	key += ".hit" if accent else ".free"
	if view.has("remaining_us") and Air.READY_US.has(action):
		age_us = _trick_age(view, age_us, Air.READY_US[action], _timeline(key)[-1])
	_select(key, age_us)


func _beat_step(view: Dictionary) -> void:
	_cross_start = -1
	_auto_offset = 0.0
	_touch(view.get("beat_touch_us", view.soft_us), view.get("beat_touch_hit", view.soft_accent))
	var age: int = view.beat_age_us
	var key := StringName("g.%s.%d.%s" % [view.beat_step, view.beat_foot, "hit" if view.beat_accent else "free"])
	var duration := _timeline(key)[-1]
	if age < duration:
		_select(key, age)
		return
	# 收势后直接从画稿交接点自主滑行。即使乱点重设了逻辑脚位，画面时钟也不回退。
	var phase_us: int = view.beat_foot * Ground.AUTO_STEP_US + age - duration
	if view.beat_step == "push":
		phase_us += Ground.DURATION_US.push
	_select(&"g.auto", posmod(phase_us, 2 * Ground.AUTO_STEP_US))


# 接招仍从按下计时。画面从确认起按剩余滞空时间分配，下一招一经确认就直接换序列。
# 原画的对正位置只是分段点。滞空充裕时按原速展开，短窗可借用部分收势，至少留 20 毫秒落脚。
func _trick_age(view: Dictionary, age_us: int, ready_us: int, length_us: int) -> int:
	var remaining_us: int = maxi(0, view.remaining_us)
	var elapsed_us := age_us
	if view.has("confirmed_us") and view.has("now_us"):
		elapsed_us = clampi(view.now_us - view.confirmed_us, 0, age_us)
	var available := elapsed_us + remaining_us
	if view.get("failed", false):
		return roundi(float(elapsed_us) * length_us / maxi(1, available))
	var lead_us := clampi(available - 40_000, MIN_TRICK_US[view.action], ready_us)
	lead_us = mini(lead_us, maxi(1, available - 20_000))
	if elapsed_us < lead_us:
		if lead_us == ready_us:
			return elapsed_us
		if view.action == "kick":
			return _kick_age(elapsed_us, lead_us)
		return floori(float(elapsed_us) * ready_us / lead_us)
	var follow_us := elapsed_us - lead_us
	var tail_us := length_us - ready_us
	return ready_us + roundi(float(follow_us) * tail_us / maxi(1, follow_us + remaining_us))


# 踢腿原画在 32～101 毫秒伸脚。最短成功窗中，屈膝、伸脚、收脚分得 10、36、14 毫秒，
# 接着用 20 毫秒准备着地。30 Hz 也能先看到伸脚再看到收脚，整段仍按顺序走过每张画。
func _kick_age(elapsed_us: int, lead_us: int) -> int:
	var room := clampf((lead_us - 60_000) / 60_000.0, 0.0, 1.0)
	var extend_us := roundi(lerpf(10_000, 32_000, room))
	var retract_us := roundi(lerpf(46_000, 101_000, room))
	if elapsed_us < extend_us:
		return floori(32_000.0 * elapsed_us / extend_us)
	if elapsed_us < retract_us:
		return 32_000 + floori(69_000.0 * (elapsed_us - extend_us) / (retract_us - extend_us))
	return 101_000 + floori(19_000.0 * (elapsed_us - retract_us) / (lead_us - retract_us))


func _wave_prefix(age_us: int, accent: bool) -> String:
	if age_us < 0:
		return ""
	if accent and age_us < 65_000:
		return "h."
	if age_us < (140_000 if accent else 100_000):
		return "w."
	return ""


func _timeline(key: StringName) -> PackedInt64Array:
	return Rig.DATA.ends[key]


func has_art() -> bool:
	if use_skeleton:
		return rig != null and rig.visible and frame_index >= 0 and texture == null
	return texture != null and (rig == null or not rig.visible)


func _select(key: StringName, age_us: int) -> void:
	var times := _timeline(key)
	var index := mini(times.bsearch(age_us, false), times.size() - 1)
	if use_skeleton:
		if rig == null:
			rig = Rig.new()
			add_child(rig)
		texture = null
		rig.visible = true
		rig.sample(key, index, age_us, _now_us, _remaining_us)
		if _touch_frame >= 0:
			queue_redraw()
	elif animation != key or frame_index != index or texture == null:
		if rig:
			rig.visible = false
			rig.reset_motion()
		texture = FRAMES.get_frame_texture(key, index)
	animation = key
	frame_index = index


# 地面密点和起跳后未决的轻触没有单独的摆臂画稿。轮旁两笔在 90 毫秒内收掉，角色帧不变。
func _touch(age_us: int, hit: bool) -> void:
	var tick := -1
	if age_us >= 0 and age_us < 90_000:
		tick = floori(age_us / 30_000.0) + (3 if hit else 0)
	if _touch_frame != tick:
		_touch_frame = tick
		queue_redraw()


func _draw() -> void:
	if _touch_frame < 0 or not has_art():
		return
	var baseline: float
	if use_skeleton:
		baseline = rig.bottom
	else:
		var tile := texture as AtlasTexture
		baseline = offset.y + tile.margin.position.y + tile.region.size.y
	var hit := _touch_frame >= 3
	var step := _touch_frame % 3
	# 前脚朝右伸出时给轮鞋让位。起跳和交叉步的支撑脚相反。
	var extended := animation.begins_with("g.save.") or animation.begins_with("g.push.0.") \
		or animation.begins_with("g.cross.0.") or animation.begins_with("a.cross.1.")
	var point := Vector2((76 if extended else 52) + step * 6, baseline - 13)
	var span: float = [15, 20, 9][step] * (1.2 if hit else 1.0)
	var ink := Color("fb688d") if hit else Color("53484a")
	var edge := Color("ffdc70") if hit else Color("67d5ac")
	var bend := point + Vector2(span * 0.55, -4)
	draw_line(point, bend, ink, 5.0, true)
	draw_line(bend, point + Vector2(span, -10), ink, 3.5, true)
	draw_line(point + Vector2(3, 7), point + Vector2(span * 0.84, 5), edge, 4.0, true)
