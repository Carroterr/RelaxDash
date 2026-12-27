extends SceneTree

const Draft := preload("res://tools/beat_lab/draft.gd")
const Batch := preload("res://tools/beat_lab/batch.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty() and args[0] == "--build":
		if args.size() > 2:
			print(JSON.stringify({"ok": false, "errors": ["用法：--build [音乐目录]"]}))
			quit(1)
			return
		_build(args[1] if args.size() == 2 and not args[1].is_empty() else "res://demo/Music")
		return
	if not args.is_empty() and args[0] == "--analyze":
		var song := Draft.new()
		var error := song.open(args[1]) if args.size() == 2 else "用法：--analyze 音源文件"
		if not error.is_empty():
			print(JSON.stringify({"confirmed": false, "error": error}))
			quit(1)
			return
		# 即使已有人工拍表，也仅报告此次根据波形独立测得的草稿。
		song.edit(song.estimate.bpm, song.estimate.first_us)
		print(JSON.stringify(song.report(), "", true, true))
		quit()
		return
	root.title = "RelaxDash   ·   拍点校准"
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_size = Vector2i(1080, 700)
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	root.min_size = Vector2i(810, 525)
	root.size = root.content_scale_size
	root.move_to_center.call_deferred()
	var panel = load("res://tools/beat_lab/panel.gd").new()
	root.add_child(panel)
	panel.start.call_deferred(args[0] if not args.is_empty() else "")


func _build(folder: String) -> void:
	var interactive := OS.get_environment("BEATLAB_INTERACTIVE") == "1"
	if interactive:
		print("正在生成曲库配置，请稍候…")
		print(ProjectSettings.globalize_path(folder))
	var result := Batch.new().build(folder)
	if interactive:
		print("已生成曲库配置" if result.ok else "曲库配置生成失败")
		print("共 %d 首，分析 %d 首，复用 %d 首，跳过 %d 首。" % [
			result.total, result.analyzed, result.reused, result.skipped])
		for detail in result.errors:
			print(detail)
		if result.ok:
			print(ProjectSettings.globalize_path(result.path))
	else:
		print(JSON.stringify(result))
	quit(0 if result.ok else 1)
