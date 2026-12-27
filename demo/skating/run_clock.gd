extends RefCounted

## Chirp 实例的原始可听时间只用于记录与判拍。进度和乐段使用最后一次可信读数。
## 集中在这里只读项目内 Chirp 0.1.0 的帧时间、校时状态和正在播放的单音轨。
const STALL := ChirpEventInstance.CLOCK_STALL
const TOLERANCE := ChirpEventInstance.RESYNC_TOLERANCE

var reliable := true
var _last_head := 0.0
var _last_stamp := 0
var _rewind := false


func _mixed_position(instance: ChirpEventInstance, since_mix: float) -> float:
	if instance._voices.size() != 1:
		return -1.0
	var player := instance._voices[0].player as AudioStreamPlayer
	if not is_instance_valid(player) or not player.playing or player.stream_paused:
		return -1.0
	# 此处与输出前的播放头比较，仅作可信度检查，不再对可听时间扣延迟。
	return player.get_playback_position() + (since_mix if since_mix <= STALL else 0.0)


func position(instance: ChirpEventInstance, raw_us: int, previous_us: int) -> int:
	var stamp := instance._processed_usec
	var head := instance.get_timeline_position()
	var age := (Time.get_ticks_usec() - stamp) / 1_000_000.0 if stamp > 0 else 0.0
	var since_mix := AudioServer.get_time_since_last_mix()
	# 同帧播放头跳转或退到上一个可信位置之前时，保留定位意图直到声音跟上。
	# 异常后 Chirp 可能从错误的播放头自动回到真实混音进度，不应重复切走法。
	if head < _last_head and (stamp == _last_stamp or reliable or instance.get_paused()
			or previous_us - raw_us > TOLERANCE * 1_000_000):
		_rewind = true
	_last_head = head
	_last_stamp = stamp
	# 短停顿可能在下一次采样前已经恢复混音。小于 CLOCK_TRUST 的偏差
	# 只会触发 Chirp 的渐进校正，此时 _clock_doubt 仍是 0。
	var correcting := absf(instance._clock_nudge) > TOLERANCE * ChirpEventInstance.CLOCK_FOLLOW
	if not instance.get_paused() and (not reliable or age > STALL or since_mix > STALL
			or correcting or instance._clock_doubt > 0 or instance._clock_hold):
		var mixed := _mixed_position(instance, since_mix)
		if since_mix > STALL or (mixed >= 0.0 and absf(mixed - (head + age)) > TOLERANCE):
			reliable = false
			return previous_us
	reliable = true
	var position_us := raw_us if _rewind else maxi(previous_us, raw_us)
	_rewind = false
	return position_us


## 旧的主线程跨度足以结束乐曲，但混音明确还在曲内时，避免 Chirp 先停流再校时。
func would_cut_tail(instance: ChirpEventInstance, gap: float, length: float) -> bool:
	var head := instance.get_timeline_position()
	if head + gap < length or not instance.is_playing() or instance.get_paused() \
			or (gap <= STALL and reliable):
		return false
	var mixed := _mixed_position(instance, AudioServer.get_time_since_last_mix())
	if mixed < 0.0 or mixed >= length or head + gap - mixed <= STALL:
		return false
	# 上一帧的长停顿可能已经让播放头领先。对齐正在混音的位置，不回放已听过的声音。
	if head - mixed > TOLERANCE:
		instance.set_timeline_position(mixed)
	return true
