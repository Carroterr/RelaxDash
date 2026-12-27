extends SceneTree

## 无头逐帧核对 SpriteFrames 和角色显示。图形驱动下可额外传入检查图路径。
const ACTOR := preload("res://demo/xiaopai.tscn")
const Air := preload("res://demo/skating/skate_air.gd")
const FRAMES: SpriteFrames = preload("res://assets/characters/skating/frames.tres")
const TILE := Vector2i(240, 290)
const COLS := 8
const TRICKS := ["spin", "scissors", "kick", "dive"]
const READY := {"spin": 220_000, "scissors": 160_000, "kick": 120_000}

var _checks := 0
var _failures := 0
var _cases := {}
var _player
var _pose


func _initialize() -> void:
	call_deferred("_check")


func _assert(ok: bool, context: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		if _failures <= 12:
			push_error(context)


func _view(action: String, air: bool, hit := false, foot := 0) -> Dictionary:
	return {
		"action": action, "airborne": air, "accent": hit, "foot": foot,
		"age_us": 0, "phase": 0.0, "failure": "", "failed": false,
		"pending": false, "pending_intent": "", "wave_us": -1,
	}


# 独立列出接口要求的动作。重新导出时即使漏掉整条序列，也能在显示前发现。
func _register() -> void:
	_cases["g.auto"] = _view("auto", false)
	for action in ["sweep", "flourish"]:
		for foot in 2:
			_cases["g.%s.%d.hit" % [action, foot]] = _view(action, false, true, foot)
	for hit in [false, true]:
		var suffix := ".hit" if hit else ".free"
		for action in ["normal", "spring", "low"]:
			_cases["g." + action + suffix] = _view(action, false, hit)
		for action in TRICKS:
			_cases["g.wobble." + action + suffix] = _view("wobble", false, hit).merged({"failure": action}, true)
			_cases["a.fail." + action + suffix] = _view(action, true, hit).merged({"failed": true}, true)
		for action in ["straight", "high", "spin", "kick", "dive", "save"]:
			_cases["a." + action + suffix] = _view(action, true, hit)
		for foot in 2:
			var side := ".%d%s" % [foot, suffix]
			for action in ["push", "cross", "crouch", "coast", "save", "arc", "boost"]:
				_cases["g." + action + side] = _view(action, false, hit, foot)
			for action in ["cross", "scissors"]:
				_cases["a." + action + side] = _view(action, true, hit, foot)
	for key in _cases.keys():
		var view: Dictionary = _cases[key]
		if view.airborne and not view.failed and (view.action in TRICKS or view.action == "save"):
			for prefix in ["h.", "w."]:
				_cases[prefix + key] = view.merged({"wave_us": 0, "wave_accent": prefix == "h."}, true)


func _expect(view: Dictionary, key: String, index: int) -> void:
	_player.show_skates(view)
	var correct: bool = _pose.animation == key and _pose.frame_index == index \
		and _pose.texture == FRAMES.get_frame_texture(key, index)
	_assert(correct, "%s[%d] @ %d us 实际 %s[%d]" % [key, index, view.age_us, _pose.animation, _pose.frame_index])


func _sample(view: Dictionary, key: String, us: int, index: int) -> void:
	view.age_us = us
	if key == "g.auto":
		view.phase = us / 600_000.0
		view.age_us = 0 # 步频只取外部相位。
	_expect(view, key, index)


func _clip(key: String) -> void:
	var count := FRAMES.get_frame_count(key)
	var view: Dictionary = _cases[key].duplicate()
	_assert(count > 0 and FRAMES.get_animation_speed(key) == 25.0, key + " 未登记帧或速率错误")
	if count == 0:
		return
	var us := 0
	var loop_index := -1
	var base := key.substr(2) if key.begins_with("h.") or key.begins_with("w.") else ""
	if base:
		_assert(count == FRAMES.get_frame_count(base), key + " 摆臂缺帧")
	for i in count:
		var tile := FRAMES.get_frame_texture(key, i) as AtlasTexture
		var duration := roundi(FRAMES.get_frame_duration(key, i) * 40_000)
		_assert(duration > 0 and tile != null and tile.atlas != null and tile.get_size() == Vector2(240, 264),
			"%s[%d] 帧时长与裁边尺寸" % [key, i])
		if tile == null or tile.atlas == null:
			continue
		_assert(Rect2(Vector2.ZERO, tile.atlas.get_size()).encloses(tile.region), "%s[%d] 图集越界" % [key, i])
		if not view.airborne:
			_assert(absf(tile.margin.position.y + tile.region.size.y - 249) <= 1, "%s[%d] 轮底接地" % [key, i])
		if base and i < FRAMES.get_frame_count(base):
			_assert(FRAMES.get_frame_duration(key, i) == FRAMES.get_frame_duration(base, i), key + " 摆臂时序偏移")
		if us == 100_000:
			loop_index = i
		_sample(view, key, us, i)
		us += duration
		_sample(view, key, us - 1, i)
	if key == "g.auto":
		_assert(us == 1_200_000, "自主步态为两步共 1.2 秒")
		_sample(view, key, us, 0)
	elif view.action == "crouch":
		_assert(us == 500_000 and loop_index > 0, key + " 入姿和续滑")
		if loop_index > 0:
			_sample(view, key, 500_000, loop_index)
			_sample(view, key, 4_099_999, count - 1)
			_sample(view, key, 4_100_000, loop_index)
	else:
		_sample(view, key, us + 1_000_000, count - 1)
	_sample(view, key, 0, 0) # 直接回退后仍显示首帧。


func _index_at(key: String, us: int) -> int:
	var count := FRAMES.get_frame_count(key)
	for i in count:
		us -= roundi(FRAMES.get_frame_duration(key, i) * 40_000)
		if us < 0:
			return i
	return count - 1


func _length(key: String) -> int:
	var total := 0
	for index in FRAMES.get_frame_count(key):
		total += roundi(FRAMES.get_frame_duration(key, index) * 40_000)
	return total


func _press() -> void:
	for foot in 2:
		for hit in [false, true]:
			var side := ".%d.%s" % [foot, "hit" if hit else "free"]
			var key := "g.crouch" + side
			for source in ["push", "cross", "save"]:
				var view := _view(source, false, hit, foot)
				view.merge({"hold_us": 139_999, "hold_accent": hit, "hold_foot": foot, "age_us": 139_999}, true)
				var main: String = "g." + source + side
				_expect(view, main, _index_at(main, 139_999))
				for held in [140_000, 170_000, 219_999, 220_000, 239_999, 240_000, 639_999, 640_000, 1_040_000]:
					view.hold_us = held
					view.action = "crouch" if held >= 220_000 else ("cross" if source == "cross" else "auto")
					view.age_us = held - 220_000 if held >= 220_000 else held
					# 自主步相或密点原有重音与本次按住不一致时，仍取本指的资格。
					view.foot = 1 - foot
					view.accent = not hit
					var visual: int = held - 140_000 if held < 640_000 else 100_000 + (held - 240_000) % 400_000
					_expect(view, key, _index_at(key, visual))
			var cross := _view("cross", false, not hit, foot)
			key = "g.cross.%d.%s" % [foot, "free" if hit else "hit"]
			for us in [0, 20_000, 40_000, 89_999, 90_000]:
				cross.age_us = 60_000 + us
				cross.soft_us = us
				cross.soft_accent = hit
				_expect(cross, key, _index_at(key, cross.age_us))
				_assert((_pose._touch_frame >= 0) == (us < 90_000), "密点回应不重开交叉")
			cross.soft_us = 0
			_player.show_skates(cross)
			_expect(_view("cross", true, hit, foot), "a.cross" + side, 0)
			_assert(_pose._touch_frame < 0, "起跳清除地面回应")


# 进入空中微划窗口先保留前招。取消、错向与落地前的晚点都不会提前转身或踢腿。
func _windup() -> void:
	for key in ["a.straight.free", "a.high.hit", "a.cross.0.free", "a.cross.1.hit",
			"a.spin.hit", "a.scissors.0.hit", "a.scissors.1.free"]:
		var base: Dictionary = _cases[key].duplicate()
		var can_kick: bool = base.action in ["spin", "scissors"]
		var intent := "kick" if can_kick else ("scissors" if base.action == "cross" else "spin")
		for hit in [false, true]:
			for us in [0, 39_999, 82_500, 100_000]:
				base.age_us = 320_000 + us
				var pending := base.merged({"pending": true, "pending_intent": intent, "pending_us": us,
					"pending_accent": hit, "wave_us": 24_000, "wave_accent": true}, true)
				var expected := _index_at(key, base.age_us)
				var prefix := "w." if can_kick and us < 100_000 else ""
				_expect(pending, prefix + key, expected)
				_assert((_pose._touch_frame >= 0) == (not can_kick and us < 90_000), "初按回应不改变朝向")
				pending.pending_intent = ""
				_expect(pending, prefix + key, expected)
				_expect(base, key, expected)
				_assert(_pose._touch_frame < 0, "取消空中按下清除轮边回应")
				_expect(_view("dive", true, hit), "a.dive.hit" if hit else "a.dive.free", 0)


# 确认之前不预演。余量充足时，无论按了多久才确认，都从原画开头按原速出招。
func _trick_timing() -> void:
	for key: String in _cases:
		var view: Dictionary = _cases[key].duplicate()
		if not key.begins_with("a.") or view.failed or not READY.has(view.action):
			continue
		var ready: int = READY[view.action]
		var length := _length(key)
		var end := FRAMES.get_frame_count(key) - 1
		var aligned := _index_at(key, ready)
		_assert(_index_at(key, ready - 1) + 1 == aligned, key + " 原画对正处分帧")
		_assert(length == ready + 340_000 and _index_at(key, ready + 299_999) < end
			and _index_at(key, ready + 300_000) == end, key + " 对正后继续收势并保留 40 毫秒落地准备")
		var miss: String = "a.fail." + view.action + (".hit" if view.accent else ".free")
		var pressed := 9_123_456
		for delay in [0, 1, 40_000, 100_000]:
			view.confirmed_us = pressed + delay
			for elapsed in [0, roundi(ready * 0.5), ready - delay, ready - 1, ready]:
				view.now_us = view.confirmed_us + elapsed
				view.age_us = delay + elapsed
				view.remaining_us = ready + 360_000 - view.age_us
				var t := _index_at(key, elapsed)
				_expect(view, key, t)
				_expect(view.merged({"wave_us": 1_000, "wave_accent": true}, true), "h." + key, t)
			var fail := view.merged({"failed": true}, true)
			for elapsed in [0, 40_000, 79_999]:
				fail.age_us = delay + elapsed
				fail.now_us = fail.confirmed_us + elapsed
				fail.remaining_us = 80_000 - elapsed
				var at := roundi(_length(miss) * elapsed / 80_000.0)
				_expect(fail, miss, _index_at(miss, at))
		view.confirmed_us = pressed
		for flight in [100_000, 420_000, 700_000]:
			for elapsed in [0, roundi(flight * 0.25), roundi(flight * 0.5), roundi(flight * 0.75), flight - 1]:
				view.age_us = ready + elapsed
				view.now_us = pressed + view.age_us
				view.remaining_us = flight - elapsed
				var visual := ready + roundi((length - ready) * elapsed / float(flight))
				var index := _index_at(key, visual)
				_expect(view, key, index)
				_expect(view.merged({"wave_us": 82_500}, true), "w." + key, index)
				if elapsed == flight - 1:
					_assert(_pose.frame_index == end, key + " 接地前到达尾帧")
				view.erase("remaining_us")
				_expect(view, key, _index_at(key, view.age_us))


# 每组为确认后可用的时间、实际出招时间。检查紧贴成功边界和跨过各分段的短窗。
func _short_windows() -> void:
	var windows := {
		"spin": [[220, 180], [240, 200], [260, 220]],
		"scissors": [[140, 115], [155, 115], [180, 140], [200, 160]],
		"kick": [[80, 60], [100, 80], [120, 100], [140, 100], [150, 110], [160, 120]],
	}
	for key: String in _cases:
		var view: Dictionary = _cases[key].duplicate()
		if not key.begins_with("a.") or view.failed or not READY.has(view.action):
			continue
		var aligned: int = READY[view.action]
		view.confirmed_us = 3_567_000
		for pair in windows[view.action]:
			var span: int = pair[0] * 1000
			var lead: int = pair[1] * 1000
			var tail := span - lead
			var samples := [[0, 0], [lead - 1, aligned - 1], [lead, aligned],
				[lead + roundi(tail * 0.5), aligned + 170_000], [span - 1, aligned + 339_999]]
			if view.action == "kick" and lead == 60_000:
				samples.append_array([[9999, 31_999], [10_000, 32_000], [45_999, 100_999], [46_000, 101_000]])
			elif view.action != "kick":
				samples.append([roundi(lead * 0.5), roundi(aligned * 0.5)])
			for sample in samples:
				var elapsed: int = sample[0]
				view.age_us = 100_000 + elapsed
				view.now_us = view.confirmed_us + elapsed
				view.remaining_us = span - elapsed
				var expected := _index_at(key, sample[1])
				_expect(view, key, expected)
				_expect(view.merged({"wave_us": 60_000}, true), "w." + key, expected)
				_expect(view.merged({"pending": true, "pending_intent": "wave", "pending_us": 1_000,
					"pending_accent": true}, true), "h." + key, expected)


func _air_view(air: Air, now_us: int) -> Dictionary:
	var view := air.view(now_us)
	view.airborne = true
	return view


# 逐微秒记录每个首帧相位能采到的姿态。间隔向上取整，30 Hz 要先伸再收，60 Hz 还要看到
# 最伸展的两张原画之一及后续并轮。额外检查先后顺序，以免只按命中帧集合漏掉倒播。
func _kick_phases(air: Air, key: String, confirmed: int, lead_us: int) -> void:
	var stretch := _index_at(key, 32_000)
	var peak := _index_at(key, 48_000)
	var after_peak := _index_at(key, 81_000)
	var retract := _index_at(key, 101_000)
	var aligned := _index_at(key, 120_000)
	var at_30 := PackedByteArray()
	var at_60 := PackedByteArray()
	at_30.resize(33_334)
	at_60.resize(16_667)
	var ordered := true
	var previous := -1
	var view := _air_view(air, confirmed)
	for us in range(lead_us + 20_000):
		view.now_us = confirmed + us
		view.age_us = 100_000 + us
		view.remaining_us = air.land_us - view.now_us
		_player.show_skates(view)
		var index: int = _pose.frame_index
		ordered = ordered and _pose.animation == key and index >= previous and (index < aligned) == (us < lead_us)
		previous = index
		var slow := us % at_30.size()
		var fast := us % at_60.size()
		if index >= stretch and index < retract:
			at_30[slow] = 1
		elif index >= retract and at_30[slow] == 1:
			at_30[slow] = 2
		if index >= peak and index < after_peak:
			at_60[fast] = 1
		elif index >= aligned and at_60[fast] == 1:
			at_60[fast] = 2
	_assert(ordered, key + " 出招不倒播，准时并轮")
	_assert(not at_30.has(0) and not at_30.has(1), key + " 30 Hz 任意相位都能看到先伸脚再收脚")
	_assert(not at_60.has(0) and not at_60.has(1), key + " 60 Hz 任意相位都能看到完全伸脚和并轮")


# 让实际空中状态依次经历错向取消、转身、按满 100 毫秒才确认踢腿。
func _late_kick() -> void:
	for hit in [false, true]:
		var air := Air.new()
		air.launch(0, "straight", false)
		air.press(30_000, hit)
		_expect(_air_view(air, 99_999), "a.straight.free", _index_at("a.straight.free", 99_999))
		air.cancel()
		_expect(_air_view(air, 100_000), "a.straight.free", _index_at("a.straight.free", 100_000))
		_assert(_pose._touch_frame < 0, "错向取消不提前转身")
		air.press(140_000, false)
		air.release(180_000)
		_expect(_air_view(air, 180_000), "a.spin.free", 0)
		air.press(400_000, hit)
		var before := _air_view(air, 499_999)
		_player.show_skates(before)
		_assert(_pose.animation == "w.a.spin.free", "按住至 99.999 毫秒仍在转身收势")
		air.advance_to(500_001)
		var key := "a.kick.hit" if hit else "a.kick.free"
		_expect(_air_view(air, 520_000), key, _index_at(key, 20_000))
		_kick_phases(air, key, 500_000, 120_000)
		_assert(air.land_us == 800_000 and air.landing() == "spring", "选帧次数不改变触地时间及接续")
		air.launch(0, "straight", false)
		air.press(140_000, false)
		air.release(180_000)
		air.press(620_000, hit)
		var kick := air.advance_to(720_001)
		_assert(kick.success and kick.remaining_us == 180_000 and kick.at_us == 720_000, "最晚确认的极限踢腿")
		_kick_phases(air, key, 720_000, 60_000)
		_expect(_air_view(air, 799_999), key, FRAMES.get_frame_count(key) - 1)
		_assert(air.land_us == 800_000 and air.landing() == "spring", "极限踢腿仍接并轮压弹")
		air.launch(0, "straight", false)
		air.press(720_000, hit)
		_expect(_air_view(air, 750_000), "a.straight.free", _index_at("a.straight.free", 750_000))
		air.release(760_000)
		_expect(_air_view(air, 790_000), "a.straight.free", _index_at("a.straight.free", 790_000))


# 同一招按满 100 毫秒才确认。物理就绪前一微秒和就绪瞬间，画面均未对正，落地结果却相反。
func _interrupt() -> void:
	for action: String in READY:
		for early in [true, false]:
			var air := Air.new()
			air.launch(0, "cross" if action == "scissors" else "straight", false)
			if action == "kick":
				air.press(20_000, false)
				air.release(60_000)
			air.press(300_000, true)
			air.advance_to(400_001)
			var at: int = 300_000 + READY[action] - int(early)
			var key := "a.scissors.0.hit" if action == "scissors" else "a." + action + ".hit"
			var index := _index_at(key, at - 400_000)
			_assert(index < _index_at(key, READY[action]), action + " 画面尚未对正")
			_expect(_air_view(air, at - 1), key, _index_at(key, at - 400_001))
			air.press(at - 1, false)
			_expect(_air_view(air, at), "w." + key, index)
			var dive := air.dive(at)
			_assert(dive.success != early and dive.at_us == at, action + " 下划成败只看物理就绪")
			_expect(_air_view(air, at), "a.fail.dive.free" if early else "a.dive.free", 0)
			_assert(air.land_us == at + 160_000 and air.landing() == ("wobble" if early else "low"),
				action + " 下划立即打断出招并改变落地姿势")
		if action != "kick":
			var air := Air.new()
			air.launch(0, "cross" if action == "scissors" else "straight", false)
			air.press(100_000, false)
			air.advance_to(200_001)
			var at: int = 100_000 + READY[action]
			air.press(at, true)
			var key := "a.scissors.0.free" if action == "scissors" else "a.spin.free"
			_expect(_air_view(air, at), "w." + key, _index_at(key, at - 200_000))
			var kick := air.release(at + 1)
			_assert(kick.action == "kick" and kick.success, action + " 画面尚未对正也可在就绪瞬间接踢腿")
			_expect(_air_view(air, at + 1), "a.kick.hit", 0)


func _arms() -> void:
	for key in ["a.spin.hit", "a.scissors.0.free", "a.scissors.1.hit", "a.kick.free", "a.dive.hit", "a.save.free"]:
		for pending in [false, true]:
			for hit in [false, true]:
				var view: Dictionary = _cases[key].duplicate()
				view.age_us = 176_200
				if pending:
					view.merge({"pending": true, "pending_intent": "wave", "pending_accent": hit,
						"wave_us": 0, "wave_accent": not hit}, true)
				else:
					view.wave_accent = hit
				var tests := {0: "h.", 64_999: "h.", 65_000: "w.", 139_999: "w.", 140_000: ""} if hit \
					else {0: "w.", 99_999: "w.", 100_000: ""}
				for us in tests:
					view["pending_us" if pending else "wave_us"] = us
					_expect(view, tests[us] + key, _index_at(key, view.age_us))


func _check() -> void:
	_register()
	_assert(FRAMES.get_animation_names().size() == _cases.size(), "资源条目数与可播放的序列数一致")
	for key in _cases:
		_assert(FRAMES.has_animation(key), "缺少轮滑序列 " + key)
	if _failures:
		quit(1)
		return
	_player = ACTOR.instantiate()
	# 逐帧与 SpriteFrames 对照。后面的 GPU 截图沿用游戏默认画法。
	_player.use_skeleton = false
	_player.scale = Vector2.ONE * 0.75
	root.add_child(_player)
	_player.force_mode(2)
	_player.show_skates(_cases["g.auto"])
	_pose = _player.get_node("SkatePose")
	_assert(_player.self_modulate.a == 0 and _pose.visible and _pose.get_child_count() == 0, "只显示整人帧")
	_assert(not _pose.centered and _pose.offset == Vector2(-120, -249) and _pose.transform == Transform2D.IDENTITY
		and _pose.global_scale == _player.scale, "画幅锚点与角色缩放")
	var total := 0
	for key in _cases:
		_clip(key)
		total += FRAMES.get_frame_count(key)
	_press()
	_windup()
	_trick_timing()
	_short_windows()
	_late_kick()
	_interrupt()
	_arms()
	var windup := _view("spin", true, true)
	windup.age_us = 91_000
	_player.show_skates(windup)
	var frozen = _pose.texture
	await create_timer(0.12).timeout
	_assert(_pose.texture == frozen, "没有物理步进时保持原帧")
	_player.hide_skates()
	_assert(not _pose.visible and _pose.texture == null and _player.self_modulate.a == 1, "隐藏时清理帧")
	_player.show_skates(windup)
	_assert(_pose.texture == frozen and _pose.visible and _player.get_child_count() == 1, "重复显示不叠加角色")
	_player.force_mode(1)
	_assert(_player.self_modulate.a == 1 and not _pose.visible and _player.frame == 48, "换走法时恢复图集")
	_player.advance(0.01, 0.9)
	_player.advance(0.01)
	_player.tap_step(INF)
	_assert(_player.frame < 72 and _player.frame >= 48, "旧走法接地缓冲可立即跟步")
	_player.free()
	var args := OS.get_cmdline_user_args()
	if not args.is_empty() and DisplayServer.get_name() != "headless":
		await _sheet(args[0])
	print("SKATE_CLIPS=", _cases.size(), " TOTAL_FRAMES=", total)
	print("POSE_CHECKS=", _checks, " FAILURES=", _failures)
	quit(1 if _failures else 0)


# 通过真实角色节点各截一帧，在 GPU 出图后检查透明边和接地线。
func _sheet(file: String) -> void:
	var viewport := SubViewport.new()
	var touch_row := ceili(_cases.size() / float(COLS))
	var kick_row := touch_row + 1
	viewport.size = TILE * Vector2i(COLS, kick_row + 2)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	root.add_child(viewport)
	var names := _cases.keys()
	names.sort()
	for i in names.size():
		var view: Dictionary = _cases[names[i]].duplicate()
		view.age_us = 69_000
		view.phase = 0.45
		var origin := Vector2(TILE * Vector2i(i % COLS, floori(i / float(COLS))))
		var actor = ACTOR.instantiate()
		viewport.add_child(actor)
		actor.position = origin + Vector2(120, 249)
		actor.show_skates(view)
		var label := Label.new()
		viewport.add_child(label)
		label.position = origin + Vector2(8, 264)
		label.text = names[i]
	# 同一帧分别检查无操作、拍外轻触、踩拍轻触和取消。
	var touch_samples := []
	for col in COLS:
		var ground := col < 4
		var hit := col % 4 == 2
		var base := _view("cross" if ground else "straight", not ground, false)
		base.age_us = 96_000 if ground else 240_000
		var actor = ACTOR.instantiate()
		viewport.add_child(actor)
		var origin := Vector2(TILE * Vector2i(col, touch_row))
		actor.position = origin + Vector2(120, 249)
		if col % 4 != 0:
			var touch := {"soft_us": 0, "soft_accent": hit} if ground else \
				{"pending": true, "pending_intent": "spin", "pending_accent": hit, "pending_us": 0}
			actor.show_skates(base.merged(touch, true))
		if col % 4 in [0, 3]:
			actor.show_skates(base)
		touch_samples.append([actor, base])
		var label := Label.new()
		viewport.add_child(label)
		label.position = origin + Vector2(8, 264)
		label.text = ("Ground " if ground else "Air ") + ["original", "free", "hit", "cancel"][col % 4]
	# 最短踢腿的 80 毫秒。前 3 张取 30 Hz，后 5 张取 60 Hz。两行分别从确认时和 12.9 毫秒后采样。
	for row in 2:
		var air := Air.new()
		air.launch(0, "straight", false)
		air.press(140_000, false)
		air.release(180_000)
		air.press(620_000, row == 1)
		air.release(720_000)
		for col in COLS:
			var hz := 30 if col < 3 else 60
			var frame := col if col < 3 else col - 3
			var us := row * 12_900 + roundi(frame * 1_000_000.0 / hz)
			var actor = ACTOR.instantiate()
			viewport.add_child(actor)
			var origin := Vector2(TILE * Vector2i(col, kick_row + row))
			actor.position = origin + Vector2(120, 249)
			actor.show_skates(_air_view(air, 720_000 + us))
			var label := Label.new()
			viewport.add_child(label)
			label.position = origin + Vector2(8, 264)
			label.text = "Kick %d Hz +%.1f ms" % [hz, us * 0.001]
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	# 部件旋转后的抗锯齿在不同屏幕位置会有舍入差。用同一像素位置去掉轻触后再画一次，
	# 保持对角色区域的逐字节检查，避免把相邻格的采样误差算成姿态差异。
	for cell in touch_samples:
		cell[0].show_skates(cell[1])
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var released := viewport.get_texture().get_image()
	var samples := {}
	for i in names.size():
		var origin := TILE * Vector2i(i % COLS, floori(i / float(COLS)))
		var sample := image.get_region(Rect2i(origin, Vector2i(240, 264)))
		var bounds := sample.get_used_rect()
		_assert(bounds.size.x > 40 and bounds.size.y > 60, names[i] + " 画面中有完整角色")
		var view: Dictionary = _cases[names[i]]
		if not view.airborne:
			_assert(absi(bounds.end.y - 249) <= 1, names[i] + " 渲染后轮底对齐")
		elif view.action in TRICKS and view.foot == 0 and view.wave_us == -1:
			# 只比较角色像素，排除标签。每一招都应能区分成败和两种力度。
			if not samples.has(view.action):
				samples[view.action] = []
			var pixels := sample.get_data()
			_assert(not samples[view.action].has(pixels), names[i] + " 与同招其他结果重复")
			samples[view.action].append(pixels)
	for action in TRICKS:
		_assert(samples.get(action, []).size() == 4, action + " 的四种结果齐全")
	for col in [0, 4]:
		var original := image.get_region(Rect2i(TILE * Vector2i(col, touch_row), Vector2i(240, 264)))
		# 只排除两笔轮边回应和抗锯齿边缘，身体、头发、轮鞋等区域必须逐像素一致。
		var strokes := Rect2i(192 if col == 0 else 168, 217, 32, 34)
		_assert(original.get_region(strokes).get_used_rect().size == Vector2i.ZERO, "轮旁回应避开角色")
		var colors := []
		for i in range(1, 4):
			var rect := Rect2i(TILE * Vector2i(col + i, touch_row), Vector2i(240, 264))
			var sample := image.get_region(rect)
			original = released.get_region(rect)
			if i == 3:
				_assert(sample.get_data() == original.get_data(), "取消后不留回应")
			else:
				var marks := sample.get_region(strokes).get_data()
				_assert(original.get_region(strokes).get_data() != marks and not colors.has(marks), "两档回应可辨")
				colors.append(marks)
				sample.blit_rect(original, strokes, strokes.position)
				_assert(sample.get_data() == original.get_data(), "轻触不重播角色")
	for row in 2:
		var previous := PackedByteArray()
		for col in COLS:
			var pos := TILE * Vector2i(col, kick_row + row)
			var sample := image.get_region(Rect2i(pos, Vector2i(240, 264)))
			_assert(sample.get_used_rect().size.y > 60 and sample.get_data() != previous,
				"最短踢腿连续样帧可辨 %d/%d" % [row, col])
			previous = sample.get_data()
	_assert(image.get_size() == viewport.size and image.save_png(file) == OK, "写入检查图 " + file)
	viewport.free()
