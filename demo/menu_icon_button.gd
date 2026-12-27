@tool
extends Button

enum Symbol { PLAY, SONG_LIST, PAUSE }

const SKINS := {
	Symbol.PLAY: {
		"normal": preload("res://assets/ui/buttons/play_normal.png"),
		"hover": preload("res://assets/ui/buttons/play_hover.png"),
		"pressed": preload("res://assets/ui/buttons/play_pressed.png"),
		"disabled": preload("res://assets/ui/buttons/play_disabled.png"),
		"focus": preload("res://assets/ui/icons/focus_large.png"),
	},
	Symbol.SONG_LIST: {
		"normal": preload("res://assets/ui/buttons/songs_normal.png"),
		"hover": preload("res://assets/ui/buttons/songs_hover.png"),
		"pressed": preload("res://assets/ui/buttons/songs_open.png"),
		"disabled": preload("res://assets/ui/buttons/songs_disabled.png"),
		"focus": preload("res://assets/ui/icons/focus_small.png"),
	},
	Symbol.PAUSE: {
		"normal": preload("res://assets/ui/buttons/pause_normal.png"),
		"hover": preload("res://assets/ui/buttons/pause_hover.png"),
		"pressed": preload("res://assets/ui/buttons/resume.png"),
		"disabled": preload("res://assets/ui/buttons/pause_disabled.png"),
		"focus": preload("res://assets/ui/icons/focus_small.png"),
	},
}

@export var symbol: Symbol = Symbol.PLAY:
	set(value):
		symbol = value
		queue_redraw()


func _draw() -> void:
	var skin: Dictionary = SKINS[symbol]
	var texture: Texture2D = skin.normal
	if disabled:
		texture = skin.disabled
	elif is_pressed():
		texture = skin.pressed
	elif is_hovered():
		texture = skin.hover

	# 小按钮的阴影和焦点弧线各留了 2 像素出血，点击范围仍为 58 × 58。
	var rect := Rect2(Vector2.ZERO, size)
	if symbol != Symbol.PLAY:
		rect = rect.grow(2.0)
	if has_focus():
		draw_texture_rect(skin.focus, rect, false)
	draw_texture_rect(texture, rect, false)
