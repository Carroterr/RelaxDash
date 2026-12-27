extends "res://tools/xiaopai/check_skating.gd"

## 用与独立回放相同的鼠标事件生成招式和接地对照。需要图形驱动。
const ACTOR := preload("res://demo/xiaopai.tscn")
const PAPER := Color("faf0dc")
const INK := Color("292225")
const ROSE := Color("bd315d")
const EXIT_NAMES := ["单脚弧滑", "蹬出加速", "并轮压弹", "低姿滑出"]
const MOVES := ["转身", "剪刀换脚", "追加踢腿", "主动落地"]
# 点按要等 40 毫秒松手才确认。取转到侧面、换脚、伸腿和下压时的姿势。
const SAMPLE_MS := [120, 112, 101, 108]

var sheet := SubViewport.new()


func _rect(x: int, y: int, w: int, h: int, color: Color) -> void:
	var rect := ColorRect.new()
	rect.position = Vector2(x, y)
	rect.size = Vector2(w, h)
	rect.color = color
	sheet.add_child(rect)


func _caption(content: String, x: int, y: int, width: int, size: int, color := INK) -> void:
	var line := Label.new()
	line.text = content
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.position = Vector2(x, y)
	line.size.x = width
	line.add_theme_font_size_override("font_size", size)
	line.add_theme_color_override("font_color", color)
	sheet.add_child(line)


func _snapshot(x: int, y: int, scale: float) -> void:
	var player := ACTOR.instantiate()
	player.position = Vector2(x, y - scale * run.height)
	player.scale = Vector2.ONE * scale
	sheet.add_child(player)
	player.show_skates(run.view())


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("需要图形驱动。")
		quit(1)
		return
	sheet.size = Vector2i(1460, 1120)
	sheet.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(sheet)
	_rect(0, 0, 1460, 1120, PAPER)
	_caption("轮滑", 0, 22, 148, 26)
	for col in 4:
		var x := 148 + col * 323
		var success := col < 2
		var shift := (col % 2) * 250
		_rect(x, 17, 304, 50, Color("8af2be") if success else Color("ffdc70"))
		var heading := "成功" if success else "失衡"
		heading += "  ·  踩拍" if shift == 0 else "  ·  拍外"
		_caption(heading, x, 23, 304, 23)
		for row in 4:
			var baseline := 308 + row * 247
			if col == 0:
				_caption(MOVES[row], 6, baseline - 119, 134, 24)
				_caption(EXIT_NAMES[row], 6, baseline - 77, 134, 18, ROSE)
			_rect(x, baseline, 304, 4, INK)
			_play("ABCD"[row] + ("1" if success else "2"), shift)
			_tick(4000 + shift + SAMPLE_MS[row])
			_snapshot(x + 76, baseline, 0.82)
			run.advance_to(run.air.land_us + 68_000)
			_snapshot(x + 226, baseline, 0.82)
	_caption("左侧为出招，右侧为触地后 68 毫秒。粉色小字为成功时的接续动作。", 0, 1074, 1460, 18)
	await RenderingServer.frame_post_draw
	var args := OS.get_cmdline_user_args()
	var file := args[0] if args.size() else "res://docs/美术设计/小拍/轮滑招式对照.png"
	var error := sheet.get_texture().get_image().save_png(file)
	sheet.free()
	print("SKATE_SHEET ", file, " ", error_string(error))
	quit(0 if error == OK else 1)
