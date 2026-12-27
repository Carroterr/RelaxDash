extends SceneTree

## godot --headless --audio-driver Dummy --script res://tools/xiaopai/check_score_stages.gd
## 在真实跑道中只控制时间和视口输入，所有分数、档位与动作均由游戏计算。
const Mode := preload("res://demo/xiaopai.gd").Mode
const SONG := "res://demo/Music/Snail's House - あめあがりのうた.tres"
const OTHER := "res://demo/Music/しゃろう - 223 AM.tres"
const THIRD := "res://demo/Music/しゃろう - 週末京都現実逃避.tres"

var lane
var beats: PackedInt64Array
var ticks := 0
var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, detail: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("%s（歌时 %d，分数 %d，阶段 %d，走法 %d）" % [
			detail, lane.raw_song_us, lane.session.judge.score, lane.score_stage, lane.session.mode])


func _state(score: int, stage: int, mode: int) -> void:
	_check(lane.session.judge.score == score and lane.get_node("HUD/Score").text == str(score)
			and lane.score_stage == stage and lane.session.mode == mode,
			"预期 %d 分，阶段 %d，走法 %d" % [score, stage, mode])


func _at(song_us: int) -> void:
	# 定位后停住 Chirp 插值，让同帧输入、物理帧使用相同的可听歌时。
	var elapsed: int = song_us - lane.raw_song_us
	ticks += elapsed
	var latency: float = root.get_node("Chirp").get_output_latency()
	lane.music_instance.set_paused(false)
	lane.music_instance.set_timeline_position(song_us * 0.000001 + latency)
	lane.music_instance.set_paused(true)
	lane._physics_process(elapsed * 0.000001)


func _button(down: bool, dy := 0) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = Vector2(180, 480 + dy)
	event.pressed = down
	root.push_input(event, true)


func _tap(song_us: int) -> void:
	_at(song_us)
	_button(true)
	_button(false)


## 只从当前实曲拍表取时刻，不使用固定拍号或模拟等距拍。
func _next_beat(wait_us := 1) -> int:
	var index := beats.bsearch(lane.raw_song_us + wait_us)
	if index >= beats.size():
		_check(false, "本曲没有足够的剩余主拍")
		return lane.raw_song_us
	return beats[index]


func _climb_to(target: int, stage: int, mode: int) -> void:
	for score in range(lane.session.judge.score + 100, target + 1, 100):
		_tap(_next_beat())
		_state(score, stage, mode)


func _climb() -> void:
	_state(0, 1, Mode.SKIP)
	_climb_to(2300, 1, Mode.SKIP)
	_tap(lane.raw_song_us + 30_000)
	_state(2300, 1, Mode.SKIP)

	# 过线时上划，下一拍在空中继续得分，落地后再换轮滑。
	_at(_next_beat())
	_button(true)
	_state(2400, 2, Mode.SKIP)
	_button(false, -16)
	_tap(_next_beat())
	_check(lane.session.airborne, "过线手势应按步行规则起跳")
	_state(2500, 2, Mode.SKIP)
	_at(lane.raw_song_us + 350_000)
	_check(not lane.session.airborne, "落地未完成")
	_state(2500, 2, Mode.SKATES)
	_climb_to(5500, 2, Mode.SKATES)

	# 轮滑上划时刚好达标，又在空中失分。落地后不补换已经失去资格的跳跳杆。
	var jump := _next_beat()
	_at(jump)
	_button(true)
	_state(5600, 2, Mode.SKATES)
	_button(false, -16)
	_tap(jump + 150_000)
	_check(lane.session.airborne, "达到跳跳杆门槛的微划仍应按轮滑起跳")
	_state(5550, 2, Mode.SKATES)
	_tap(jump + 250_000)
	_at(jump + 900_000)
	_check(not lane.session.airborne, "空中失分后应按轮滑落地")
	_state(5500, 2, Mode.SKATES)
	_climb_to(9500, 2, Mode.POGO)

	# 按下升到第三档，按住直到五秒后的第一个主拍，松手前仍应使用跳跳杆。
	_at(_next_beat())
	_button(true)
	_at(_next_beat(5_000_001))
	_state(9600, 3, Mode.POGO)
	_check(lane.player.mode == Mode.POGO, "长按超过五秒，旧走法应保持")
	_check(not lane.session.pogo.active, "按住期间没有新拍输入，不能让跳跳杆无限续转")
	_button(false)
	_state(9700, 3, Mode.SCOOTER)
	_check(not lane.session.pogo.active, "跨档长按松手得分后不能再开一圈旧动作")
	_climb_to(15900, 3, Mode.SCOOTER)

	# 达到飞行门槛时上划。立即显示四档，骑车跳落地后才能牵起气球。
	_at(_next_beat())
	_button(true)
	_state(16000, 4, Mode.SCOOTER)
	_button(false, -16)
	_at(_next_beat())
	_check(lane.session.airborne and not lane.player.get_node("Balloon").visible, "起飞不能打断骑车跳")
	_at(_next_beat())
	_state(16000, 4, Mode.BALLOON)


func _altitude() -> float:
	return lane.resting_y - lane.player.position.y


func _sample(song_us: int) -> float:
	_at(song_us)
	var height := _altitude()
	_check(height >= 0.0 and height <= 84.001, "气球离地 %.3f 像素，超出 0–84 范围" % height)
	return height


func _flight() -> void:
	var balloon: Sprite2D = lane.player.get_node("Balloon")
	var start: int = lane.raw_song_us
	_check(balloon.visible and is_zero_approx(_altitude()), "气球应从地面开始上升")
	var first := balloon.frame
	var low := _sample(start + 600_000)
	_check(low > 0.0 and low < 9.0 and balloon.frame != first, "前 0.6 秒缓起，牵绳动作正常推进")
	var mid := _sample(start + 1_800_000)
	_check(mid > 24.0 and mid < 60.0, "起飞 1.8 秒应在半空")
	var floating := balloon.frame
	var high := _sample(start + 3_480_000)
	_check(high > mid and high < 84.0 and floating != balloon.frame, "起飞应有约 3.6 秒的上升与摆动")
	var peak := _sample(start + 3_600_000)
	var top := _sample(start + 3_900_000)
	_check(maxf(peak, top) > 83.5 and top > 78.0, "3.9 秒内应升至接近 84 像素，悬停只轻微浮动")

	# 一次拍外失分，再在下降中段踩中新拍。反向时保持当前高度。
	_button(true)
	_button(false)
	_state(15950, 3, Mode.BALLOON)
	var recovery := _next_beat(1_500_000)
	var turn := _sample(recovery)
	_check(turn > 24.0 and turn < 65.0, "拍外降档应缓降至半空")
	_button(true)
	_button(false)
	_state(16050, 4, Mode.BALLOON)
	_check(absf(_altitude() - turn) < 0.5, "回升瞬间高度不应跳变")
	var braking := _sample(recovery + 50_000)
	_check(braking <= turn + 0.25 and braking > turn - 4.0, "反向时先缓住下降速度")
	_check(_sample(recovery + 900_000) > turn, "重新达标后应从半空回升")
	_check(_sample(recovery + 3_900_000) > 78.0, "回升后重新进入巡航")

	# 分别覆盖点击重音和上划到达跳跃顶点的时刻。同拍重复操作不应重复加分。
	var press := _next_beat()
	_tap(press)
	_sample(press + 80_000)
	_button(true)
	_button(false, -16)
	for dt in [100_000, 250_000, 360_000, 550_000, 750_000]:
		_sample(press + 80_000 + dt)
	_state(16150, 4, Mode.BALLOON)


func _landing() -> void:
	for i in 3:
		_tap(_next_beat() + 150_000)
	_state(16000, 4, Mode.BALLOON)
	# 第四次拍外按下立即掉档。按住期间不降落，向下划过阈值后松手不再判拍。
	var drop := _next_beat() + 150_000
	_at(drop)
	_button(true)
	_state(15950, 3, Mode.BALLOON)
	_check(_sample(drop + 1_000_000) > 78.0, "手势未结束前仍应悬停")
	_button(false, 16)
	_state(15950, 3, Mode.BALLOON)
	var start: int = lane.raw_song_us
	_check(_sample(start + 600_000) > 70.0, "降档前 0.6 秒仍应在高处")
	var mid := _sample(start + 1_800_000)
	_check(mid > 24.0 and mid < 60.0, "下降 1.8 秒应在半空")

	# 暂停十秒，停手累计时间保留，恢复后仅按实际游玩时间扣分。
	var before: int = lane.session.now_us
	lane.pause_run()
	ticks += 10_000_000
	_check(not lane.get_node("HUD/ScoreStage").visible, "暂停隐藏档位")
	lane.resume_run(lane.music_event)
	_at(start + 1_801_000)
	_check(lane.session.now_us == before and lane.get_node("HUD/ScoreStage").visible, "暂停冻结计时")
	_check(is_equal_approx(_altitude(), mid), "恢复首帧保持暂停前的高度")
	_state(15950, 3, Mode.BALLOON)
	# 恢复首帧重新建立时钟原点，上述 1 毫秒音频推进不计入游玩时间。
	start += 1_000
	var balloon: Sprite2D = lane.player.get_node("Balloon")
	_sample(start + 2_850_000)
	var landing_frame := balloon.frame
	var low := _sample(start + 3_480_000)
	_check(low > 0.0 and low < 9.0 and balloon.visible and balloon.frame != landing_frame,
			"最后一段应缓落接车，3.5 秒前仍未着地")
	_sample(start + 3_880_000)
	_at(start + 3_900_000)
	_state(15950, 3, Mode.SCOOTER)
	_check(not balloon.visible and is_zero_approx(_altitude()), "3.9 秒内落地收起气球并骑车")
	_at(start + 4_999_999)
	_state(15950, 3, Mode.SCOOTER)
	_at(start + 5_000_000)
	_state(15850, 3, Mode.SCOOTER)
	_at(start + 5_999_999)
	_state(15850, 3, Mode.SCOOTER)
	_at(start + 6_000_000)
	_state(15750, 3, Mode.SCOOTER)
	_at(start + 10_000_000)
	_state(15350, 3, Mode.SCOOTER)


func _ride_handoff() -> int:
	# 90 BPM 持续逐拍轻点。到 9,600 分先更新星标，原来的转圈还没结束。
	_climb_to(2300, 1, Mode.SKIP)
	_climb_to(5500, 2, Mode.SKATES)
	_climb_to(9500, 2, Mode.POGO)
	var gate := _next_beat()
	_at(gate - 1_000)
	_check(lane.session.pogo.active and _altitude() > 0.0, "慢歌连续踩拍应能在空中接到下一拍")
	_tap(gate)
	_state(9600, 3, Mode.POGO)
	_check(lane.session.pogo.active and _altitude() > 0.0, "升档不应把跳跳杆瞬间拉回地面")
	_tap(_next_beat())
	# 最迟在过线后一拍加收势时间落地。下一拍得分，但不得延长旧走法。
	_at(gate + 1_050_000)
	_state(9700, 3, Mode.SCOOTER)
	_check(not lane.session.pogo.active and is_zero_approx(_altitude()), "持续点按也应按时落地上车")
	var nod := _next_beat()
	_tap(nod)
	_at(nod + 65_000)
	_state(9800, 3, Mode.SCOOTER)
	var ride: Sprite2D = lane.player.get_node("Ride")
	_check(ride.visible and ride.frame >= 24 and is_zero_approx(_altitude()),
			"上车后的踩拍应立即点头，车轮贴地")
	return nod


func _recover_pogo() -> int:
	# 在 5,600 分起转，三次拍外输入使目标短暂变成轮滑。
	var start := _next_beat()
	_tap(start)
	_state(5700, 2, Mode.POGO)
	for offset in [130_000, 230_000, 330_000]:
		_tap(start + offset)
	_state(5550, 2, Mode.POGO)
	_check(lane.session.pogo.active and _altitude() > 0.0, "跌破 5,600 分应先在空中收势")
	var hit := _next_beat()
	_tap(hit)
	_state(5650, 2, Mode.POGO)
	# 旧圈在本拍后约 300 毫秒到期。再过 100 毫秒还在半空，才能证明确实接上了这一拍。
	_at(hit + 400_000)
	_check(lane.session.mode == Mode.POGO and lane.session.pogo.active and _altitude() > 0.0,
			"落地前踩拍回到跳跳杆应立即续转，不能吞掉回档的这一拍")
	var last := hit + 430_000
	_tap(last)
	_state(5600, 2, Mode.POGO)
	return last


func _change_song(path: String) -> bool:
	lane.pause_run()
	lane.resume_run(load(path))
	beats = lane.SongBeats.for_event(lane.music_event)
	_state(0, 1, Mode.SKIP)
	_check(lane.session.judge.history.is_empty() and lane.player.position.y == lane.resting_y
			and not lane.player.get_node("Balloon").visible, "换歌重置动作、位置和判定历史")
	if lane.music_instance == null or beats.is_empty():
		_check(false, "测试曲与拍表加载失败")
		return false
	return true


func _switch_song() -> void:
	_climb_to(15950, 3, Mode.SCOOTER)
	_tap(_next_beat())
	_check(_sample(lane.raw_song_us + 1_800_000) > 24.0, "换歌测试必须在飞行中进行")
	_state(16050, 4, Mode.BALLOON)
	if not _change_song(OTHER):
		return

	# 空闲第 5 秒扣第一笔，此后每秒 100。长帧只按实际经过的完整周期结算。
	var nod := _ride_handoff()
	_at(nod + 6_000_000)
	_state(9600, 3, Mode.SCOOTER)
	_at(nod + 7_000_000)
	_state(9500, 2, Mode.POGO)
	_at(nod + 46_000_000)
	_state(5600, 2, Mode.POGO)
	var last := _recover_pogo()
	_at(last + 5_000_000)
	_state(5500, 2, Mode.SKATES)
	_at(last + 36_000_000)
	_state(2400, 2, Mode.SKATES)
	_at(last + 37_000_000)
	_state(2300, 1, Mode.SKIP)
	_at(last + 60_000_000)
	_state(0, 1, Mode.SKIP)

	# 90 BPM 的第 5 秒位于两拍正中。只扣本次拍外的 50 分，同时切回步行。
	_climb_to(2300, 1, Mode.SKIP)
	_tap(_next_beat())
	_state(2400, 2, Mode.SKATES)
	_tap(lane.raw_song_us + 5_000_000)
	_state(2350, 1, Mode.SKIP)

	# 第三曲逐拍升至飞行。第 6 秒正好是另一个主拍，按下应保留第 5 秒的扣分并抵消本秒扣分。
	if not _change_song(THIRD):
		return
	_ride_handoff()
	_climb_to(15900, 3, Mode.SCOOTER)
	var gate := _next_beat()
	_tap(gate)
	_state(16000, 4, Mode.BALLOON)
	_check(_sample(gate + 3_600_000) > 83.5, "慢歌也应能完整升至飞行上限")
	_at(gate + 5_000_000)
	_state(15900, 3, Mode.BALLOON)
	_tap(gate + 6_000_000)
	_state(16000, 4, Mode.BALLOON)
	_check(_sample(gate + 9_600_000) > 78.0, "扣分到期同刻按下可回到第四阶段")

	lane.pause_run()
	lane.song_mode_practice = true
	lane.resume_run(load(SONG))
	_at(14_700_000)
	_check(lane.session.mode == Mode.SKATES and not lane.get_node("HUD/ScoreStage").visible,
			"练习模式仍按音乐标记切换走法")


func _run() -> void:
	lane = load("res://demo/runner_demo.tscn").instantiate()
	lane.music_event = load(SONG)
	lane.start_delay_seconds = 0.0
	lane.clock_ticks = func(): return ticks
	root.add_child(lane)
	lane._physics_process(0.0)
	beats = lane.SongBeats.for_event(lane.music_event)
	_check(lane.music_instance != null and not beats.is_empty(), "测试曲与拍表加载失败")
	if not failures:
		_climb()
		_flight()
		_landing()
		_switch_song()
	lane.queue_free()
	# 等跑道离树后再计时，留出混音线程释放连续定位产生的播放实例的时间。
	await process_frame
	await create_timer(0.3).timeout
	print("SCORE_STAGE_CHECKS=", checks, " FAILURES=", failures)
	quit(1 if failures else 0)
