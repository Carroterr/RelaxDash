@tool
extends Button

enum Symbol { PLAY, SONG_LIST, BACK }

const INK := Color("262125")
const CREAM := Color("fff3dd")
const PINK := Color("ee85aa")
const YELLOW := Color("f5ce78")
const SHADOW := Color("422a4638")
const PLAY_EDGE := [
	Vector2(-45, -11), Vector2(-38, -31), Vector2(-24, -41), Vector2(-2, -45),
	Vector2(18, -43), Vector2(37, -32), Vector2(46, -16), Vector2(47, 5),
	Vector2(39, 26), Vector2(24, 40), Vector2(4, 45), Vector2(-18, 43),
	Vector2(-36, 32), Vector2(-44, 16), Vector2(-47, 2),
]
const TAB_EDGE := [
	Vector2(-19, -15), Vector2(-13, -20), Vector2(12, -20), Vector2(19, -16),
	Vector2(21, 12), Vector2(16, 19), Vector2(-11, 20), Vector2(-19, 15),
]

@export var symbol: Symbol = Symbol.PLAY:
	set(value):
		symbol = value
		queue_redraw()


func _draw() -> void:
	var large := symbol == Symbol.PLAY
	var center := size * 0.5
	var fill := PINK if large else YELLOW
	if disabled:
		fill = fill.lerp(CREAM, 0.65)
	elif is_pressed():
		fill = fill.darkened(0.12)
		center += Vector2(1.0, 2.0)
	elif is_hovered():
		fill = fill.lightened(0.18)

	if has_focus():
		_draw_focus_marks(size * 0.5, 55.0 if large else 26.0)
	if large:
		_draw_sticker(center, PackedVector2Array(PLAY_EDGE), fill, 5.1)
		_draw_play()
	else:
		_draw_sticker(center, PackedVector2Array(TAB_EDGE), fill, 3.5)
		if symbol == Symbol.SONG_LIST:
			_draw_song_list()
		else:
			draw_polyline(PackedVector2Array([Vector2(5, -9), Vector2(-5, 0), Vector2(6, 9)]), INK, 3.8, true)


func _draw_sticker(center: Vector2, edge: PackedVector2Array, fill: Color, stroke: float) -> void:
	draw_set_transform(center + Vector2(3, 4))
	draw_colored_polygon(edge, SHADOW)
	draw_set_transform(center)
	draw_colored_polygon(edge, fill)
	var split := floori(edge.size() * 0.5)
	draw_polyline(edge.slice(0, split + 1), INK, stroke, true)
	draw_polyline(edge.slice(split), INK, stroke * 0.73, true)
	draw_line(edge[-1], edge[0] + Vector2(-0.5, 1.4), INK, stroke * 0.64, true)


func _draw_play() -> void:
	var triangle := PackedVector2Array([Vector2(-13, -21), Vector2(24, -2), Vector2(-11, 20)])
	draw_colored_polygon(triangle, CREAM)
	triangle.append(triangle[0])
	draw_polyline(triangle, INK, 4.9, true)
	draw_line(Vector2(-32, -20), Vector2(-26, -28), Color("ffcad7"), 4.0, true)


func _draw_song_list() -> void:
	draw_line(Vector2(-11, -7), Vector2(-3, -8), INK, 2.8, true)
	draw_line(Vector2(-10, 0), Vector2(-4, 0), INK, 2.4, true)
	draw_line(Vector2(-10, 7), Vector2(-5, 6), INK, 2.7, true)
	draw_circle(Vector2(5, 6), 3.7, INK, true, -1.0, true)
	draw_polyline(PackedVector2Array([Vector2(8, 5), Vector2(8, -9), Vector2(13, -5)]), INK, 2.8, true)


func _draw_focus_marks(center: Vector2, radius: float) -> void:
	draw_arc(center, radius, 2.95, 3.6, 13, INK, 1.8, true)
	draw_arc(center, radius + 0.5, -0.13, 0.52, 13, INK, 1.8, true)
