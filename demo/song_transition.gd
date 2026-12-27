extends TextureRect

const FADE_IN_TIME := 0.2


func play(switch_level: Callable, reveal_time: float) -> void:
	self_modulate.a = 0.0
	show()
	var tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(self, "self_modulate:a", 1.0, FADE_IN_TIME)
	tween.tween_callback(switch_level)
	# 关卡的开场等待与背景淡出同步。
	tween.tween_property(self, "self_modulate:a", 0.0, reveal_time)
	await tween.finished
	hide()
