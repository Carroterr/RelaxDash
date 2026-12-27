extends Control

const Draft := preload("res://tools/beat_lab/draft.gd")
const Batch := preload("res://tools/beat_lab/batch.gd")
const SongBeats := preload("res://demo/skating/song_beats.gd")
const Waveform := preload("res://tools/beat_lab/waveform.gd")
const Judge := preload("res://demo/skating/beat_judge.gd")
const INK := Color("202a35")
const PAPER := Color("fffaf0")
const MUTED := Color("596474")
const TEAL := Color("126e61")
const ACCENT := Color("ff9678")
const MUSIC := SongBeats.MAP_DIR

var song: Draft
var _worker := Thread.new()
var _pending: Draft
var _batch: Batch
var _player := AudioStreamPlayer.new()
var _judge := Judge.new()
var _latency := 0.0
var _from := 0.0
var _click := true
var _wave := Waveform.new()
var _list := ItemList.new()
var _picker := FileDialog.new()
var _confirm := ConfirmationDialog.new()
var _open: Button
var _build: Button
var _play: Button
var _toggle: Button
var _restore: Button
var _save: Button
var _bpm: SpinBox
var _offset: SpinBox
var _title: Label
var _time: Label
var _tap: Label
var _status: Label
var _count: Label
var _estimate: Label
var _saved: Label
var _evidence: Label
var _advice := ""
var _controls: Array[Button] = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_player)
	_player.finished.connect(_finished)
	_label(84, 17, 172, "拍点校准", 27)
	_title = _label(231, 17, 450, "本地音乐", 19)
	_build = _button(694, 17, 169, "生成曲库配置", _build_library, TEAL)
	_build.tooltip_text = "扫描 demo/Music 下的 MP3、WAV 和 Ogg Vorbis，生成 beats.json。不会提交当前试听草稿。"
	_open = _button(875, 17, 173, "打开音乐", _choose, INK)
	_wave.position = Vector2(30, 76)
	_wave.size = Vector2(1020, 222)
	_wave.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_wave.seek.connect(_seek)
	add_child(_wave)
	_play = _button(32, 315, 90, "试听", _play_stop, TEAL)
	_time = _label(139, 315, 212, "00:00.000 / 00:00.000", 16)
	_button(356, 315, 70, "曲头", _jump.bind(0.0))
	_button(433, 315, 70, "中段", _jump.bind(0.5))
	_button(510, 315, 70, "曲尾", _jump.bind(1.0))
	_toggle = _button(600, 315, 118, "拍声  开", _toggle_click, INK)
	_tap = _label(738, 315, 310, "试听时按空格试拍   ·   ±90 ms", 16, MUTED)
	_label(32, 373, 320, "主拍 BPM", 17, MUTED)
	_label(355, 373, 350, "首拍偏移  /  ms", 17, MUTED)
	_bpm = _number(32, 416, 154, SongBeats.MIN_BPM, SongBeats.MAX_BPM, 0.001)
	_button(197, 416, 61, "半速", _multiply.bind(0.5))
	_button(266, 416, 61, "倍速", _multiply.bind(2.0))
	_offset = _number(355, 416, 156, 0.0, 10000.0, 0.001)
	_button(521, 416, 49, "−1", _nudge.bind(-1))
	_button(577, 416, 49, "+1", _nudge.bind(1))
	_button(633, 416, 85, "移半拍", _shift)
	_estimate = _label(32, 482, 555, "等待分析", 17)
	_button(594, 482, 124, "采用估算", _use_estimate)
	_saved = _label(32, 529, 555, "", 17, TEAL)
	_restore = _button(594, 529, 124, "还原配置", _use_saved)
	_evidence = _label(32, 575, 685, "", 16, MUTED)
	_count = _label(754, 373, 294, "逐拍时间  /  秒", 17, MUTED)
	_list.position = Vector2(754, 416)
	_list.size = Vector2(294, 190)
	_list.add_theme_stylebox_override("panel", _box(Color("f2ecdf")))
	_list.add_theme_color_override("font_color", INK)
	_list.add_theme_color_override("font_selected_color", PAPER)
	_list.add_theme_stylebox_override("selected", _box(TEAL))
	_list.add_theme_stylebox_override("selected_focus", _box(TEAL))
	_list.add_theme_constant_override("v_separation", 7)
	_list.item_selected.connect(_select_beat)
	add_child(_list)
	_status = _label(32, 634, 807, "选择音源，或将音乐文件拖入窗口。", 16, MUTED)
	_save = _button(875, 634, 173, "确认保存拍表", _request_save, ACCENT)
	_picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_picker.access = FileDialog.ACCESS_FILESYSTEM
	_picker.use_native_dialog = true
	_picker.filters = PackedStringArray(["*.mp3,*.wav,*.ogg ; MP3, WAV, Ogg Vorbis"])
	_picker.current_dir = ProjectSettings.globalize_path(MUSIC)
	_picker.file_selected.connect(start)
	add_child(_picker)
	_confirm.title = "确认用于正式判定"
	_confirm.ok_button_text = "确认并保存"
	_confirm.cancel_button_text = "取消"
	_confirm.confirmed.connect(_save_confirmed)
	add_child(_confirm)
	get_window().files_dropped.connect(_drop)
	_enable(false)


func _draw() -> void:
	draw_rect(Rect2(0, 0, 1080, 700), PAPER)
	draw_circle(Vector2(53, 37), 22.0, ACCENT)
	draw_polyline(PackedVector2Array([Vector2(37, 37), Vector2(44, 37), Vector2(49, 27),
		Vector2(55, 48), Vector2(61, 35), Vector2(68, 35)]), INK, 3.0, true)
	for y in [366, 620]:
		draw_line(Vector2(31, y), Vector2(1048, y), Color("dcd5c8"), 1.0)
	for number in [_bpm, _offset]:
		draw_style_box(_box(INK), number.get_rect())


func _box(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(8)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	return style


func _label(x: float, y: float, width: float, value: String, px: int, color := INK) -> Label:
	var label := Label.new()
	label.text = value
	label.position = Vector2(x, y)
	label.size = Vector2(width, 40)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.add_theme_font_size_override("font_size", px)
	label.add_theme_color_override("font_color", color)
	add_child(label)
	return label


func _button(x: float, y: float, width: float, value: String, action: Callable,
		bg := Color("eee8db")) -> Button:
	var button := Button.new()
	button.text = value
	button.position = Vector2(x, y)
	button.size = Vector2(width, 40)
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var fg := PAPER if bg == INK or bg == TEAL else INK
	for state in ["normal", "pressed", "hover", "disabled"]:
		var color := bg
		if state == "pressed":
			color = bg.darkened(0.18)
		elif state == "hover":
			color = bg.lerp(Color("64d7be"), 0.3)
		elif state == "disabled":
			color = Color("f1ecdf")
		button.add_theme_stylebox_override(state, _box(color))
		button.add_theme_color_override("font_color" if state == "normal" else "font_" + state + "_color",
			fg if state != "disabled" else Color("9c998f"))
	button.pressed.connect(action)
	add_child(button)
	_controls.append(button)
	return button


func _number(x: int, y: int, width: int, minimum: float, maximum: float, step: float) -> SpinBox:
	var spin := SpinBox.new()
	spin.position = Vector2(x, y)
	spin.size = Vector2(width, 40)
	spin.min_value = minimum
	spin.max_value = maximum
	spin.step = step
	spin.value_changed.connect(_edit)
	var input := spin.get_line_edit()
	input.add_theme_font_size_override("font_size", 22)
	input.add_theme_stylebox_override("normal", _box(INK))
	input.add_theme_color_override("font_color", PAPER)
	add_child(spin)
	return spin


func _enable(active: bool) -> void:
	for button in _controls:
		button.disabled = not active
	_bpm.editable = active
	_offset.editable = active
	_bpm.visible = active
	_offset.visible = active
	_open.disabled = _worker.is_started()
	_build.disabled = _worker.is_started()
	_restore.disabled = not active or song.saved.is_empty()


func _choose() -> void:
	_stop()
	_picker.popup_centered_ratio(0.75)


func _drop(files: PackedStringArray) -> void:
	if not files.is_empty() and not _confirm.visible and not _picker.visible:
		start(files[0])


func start(path: String) -> void:
	if _worker.is_started():
		return
	if path.is_empty():
		for file in DirAccess.get_files_at(MUSIC):
			if file.get_extension().to_lower() in SongBeats.EXTENSIONS:
				path = MUSIC.path_join(file)
				break
	if path.is_empty():
		return
	_stop()
	song = null
	_player.stream = null
	_wave.set_song(null)
	_title.text = path.get_file()
	_title.tooltip_text = path
	_status.text = "正在本地分析起音和拍速…"
	_status.tooltip_text = ""
	_estimate.text = "分析中…"
	_saved.text = ""
	_evidence.text = ""
	_list.clear()
	_count.text = "逐拍时间  /  秒"
	_time.text = ""
	_pending = Draft.new()
	if _worker.start(_pending.open.bind(path)) != OK:
		_status.text = "无法启动分析线程。"
		_estimate.text = "无法估拍"
	_enable(false)


func _exit_tree() -> void:
	if _worker.is_started():
		_worker.wait_to_finish()


func _build_library(folder := MUSIC) -> void:
	if _worker.is_started() or _confirm.visible:
		return
	_batch = Batch.new()
	if _worker.start(_batch.build.bind(folder)) != OK:
		_batch = null
		_status.text = "无法启动曲库分析线程。"
		return
	# 共用一个后台线程。生成期间仍可试听、编辑，暂时禁止换曲和写入同一份配置。
	_open.disabled = true
	_build.disabled = true
	_build.text = "正在生成…"
	_save.disabled = true
	_status.text = "正在扫描 %s，未保存的校准值会保留在窗口中。" % folder
	_status.tooltip_text = ProjectSettings.globalize_path(folder)


func _finish_library(result: Variant) -> void:
	_batch = null
	_open.disabled = false
	_build.disabled = false
	_build.text = "生成曲库配置"
	_save.disabled = song == null or song.beats.size() < 2
	if not result is Dictionary or result.is_empty():
		_status.text = "曲库生成中断，请检查控制台输出。"
		return
	if result.ok and song != null:
		# 只刷新磁盘上的条目，保留编辑框、试听位置和草稿拍点。
		song.refresh_saved()
		_show_saved()
	var summary := "已生成 beats.json" if result.ok else "曲库配置生成失败"
	_status.text = "%s   ·   共 %d 首，分析 %d 首，复用 %d 首，跳过 %d 首" % [
		summary, result.total, result.analyzed, result.reused, result.skipped]
	_status.tooltip_text = ProjectSettings.globalize_path(result.path)
	if not result.errors.is_empty():
		_status.text += "   ·   " + str(result.errors[0])
		for detail in result.errors:
			_status.tooltip_text += "\n" + str(detail)


func _process(_delta: float) -> void:
	if _worker.is_started() and not _worker.is_alive():
		if _batch != null:
			_finish_library(_worker.wait_to_finish())
			return
		var error: String = _worker.wait_to_finish()
		if not error.is_empty():
			_estimate.text = "无法估拍"
			_status.text = error
			_pending = null
			_enable(false)
			return
		_offset.max_value = (_pending.duration_us - 1) * 0.001
		song = _pending
		_pending = null
		_enable(true)
		_wave.set_song(song)
		_estimate.text = "波形估算     %.3f BPM    ·    %.3f ms    ·    脉冲 %.3f 次/分" % [
			song.estimate.bpm, song.estimate.first_us * 0.001, song.estimate.pulse_bpm]
		_show_saved()
		_apply(song.bpm, song.first_us)
	if _player.playing:
		_position(_audible())


func _show_saved() -> void:
	_restore.disabled = song.saved.is_empty()
	if song.saved.is_empty():
		_saved.text = "本曲暂无配置，当前为试听草稿。"
		return
	var source := "人工确认" if song.saved.get("confirmed", true) else "自动配置"
	_saved.text = "%s     %.3f BPM    ·    %.3f ms    ·    %d 拍" % [
		source, song.saved.bpm, song.saved.first_us * 0.001, song.saved.beats_us.size()]


func _edit(_value: float) -> void:
	if song != null:
		_apply(_bpm.value, roundi(_offset.value * 1000.0))


func _use_estimate() -> void:
	_apply(song.estimate.bpm, song.estimate.first_us)


func _use_saved() -> void:
	_apply(song.saved.bpm, song.saved.first_us)


func _multiply(factor: float) -> void:
	var bpm := song.bpm * factor
	if bpm < _bpm.min_value or bpm > _bpm.max_value:
		_status.text = "主拍范围为 30 至 320 BPM。"
		return
	_apply(bpm, song.first_us)


func _nudge(ms: int) -> void:
	var offset := song.first_us + ms * 1000
	if offset < 0:
		offset += roundi(60000000.0 / song.bpm)
	_apply(song.bpm, offset)


func _shift() -> void:
	# 比较和移动使用同一个整数半拍，确保 90 BPM 在零点切换两次时回到原位。
	var half := roundi(30000000.0 / song.bpm)
	var direction := 1 if song.first_us % (2 * half) < half else -1
	_apply(song.bpm, song.first_us + direction * half)


func _apply(bpm: float, offset_us: int) -> void:
	_stop()
	_player.stream = null
	_bpm.set_value_no_signal(bpm)
	_offset.set_value_no_signal(offset_us / 1000.0)
	song.edit(_bpm.value, roundi(_offset.value * 1000.0))
	_judge.reset(song.beats, song.duration_us)
	_list.clear()
	for i in song.beats.size():
		_list.add_item("#%04d             %.6f" % [i, song.beats[i] * 0.000001])
	_count.text = "逐拍时间  /  秒     ·     %d 拍" % song.beats.size()
	_position(_wave.seconds)
	var evidence := song.scan.measure_grid(song.bpm, song.first_us * 0.001)
	var c: Array = evidence.coverage
	_evidence.text = "±20 ms 内有起音的主拍     前段 %d%%      中段 %d%%      后段 %d%%" % [
		roundi(c[0] * 100), roundi(c[1] * 100), roundi(c[2] * 100)]
	_advice = song.estimate.warning
	if song.beats.size() < 2:
		_advice = "拍表至少需要两个主拍，请减小首拍偏移。"
	elif not evidence.stable and song.estimate.reliability != "low":
		_advice = "近拍起音较少，请核对偏移、倍速和曲尾漂移。"
	var changed := song.saved.is_empty() or PackedInt64Array(song.saved.beats_us) != song.beats
	_status.text = ("试听草稿   ·   " if changed else "当前配置   ·   ") + _advice
	_status.tooltip_text = ""
	_save.disabled = _worker.is_started() or song.beats.size() < 2


func _toggle_click() -> void:
	var playing := _player.playing
	_stop()
	_click = not _click
	_toggle.text = "拍声  开" if _click else "拍声  关"
	_player.stream = null
	if playing:
		_play_stop()


func _finished() -> void:
	_stop()
	_position(0)
	_wave.center()


func _stop() -> void:
	_player.stop()
	_play.text = "试听"
	_tap.text = "试听时按空格试拍   ·   ±90 ms"


func _play_stop() -> void:
	if _player.playing:
		_stop()
		return
	if _player.stream == null:
		_player.stream = song.preview(_click)
	if _wave.seconds >= song.audio.get_length() - 0.01:
		_position(0)
	_from = _wave.seconds
	_latency = AudioServer.get_output_latency()
	_judge.reset(song.beats, song.duration_us)
	_player.play(_from)
	_play.text = "暂停"


func _audible() -> float:
	return maxf(_from, _player.get_playback_position() + AudioServer.get_time_since_last_mix() - _latency)


func _input(event: InputEvent) -> void:
	if _player.playing and event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_SPACE:
		get_viewport().set_input_as_handled()
		var result := _judge.press(roundi(_audible() * 1e6), Time.get_ticks_usec(), "key", -1)
		if result.judged:
			var outcome := "拍外" if not result.accent else ("+100" if result.delta else "同拍")
			_tap.text = "#%d    %+.1f ms    %s" % [result.beat_index, result.error_us * 0.001, outcome]


func _select_beat(index: int) -> void:
	_jump_to(maxf(0.0, song.beats[index] * 0.000001 - 0.6))


func _jump(fraction: float) -> void:
	_jump_to(maxf(0.0, (song.audio.get_length() - 10.0) * fraction))


func _jump_to(seconds: float) -> void:
	var playing := _player.playing
	_seek(seconds)
	_wave.center()
	if playing:
		_play_stop()


func _seek(seconds: float) -> void:
	_stop()
	_position(seconds)


func _position(seconds: float) -> void:
	_wave.move_to(seconds)
	_time.text = _clock_text(_wave.seconds) + " / " + _clock_text(song.audio.get_length())


func _clock_text(seconds: float) -> String:
	var ms := roundi(seconds * 1000)
	return "%02d:%02d.%03d" % [floori(ms / 60000.0), floori(ms / 1000.0) % 60, ms % 1000]


func _request_save() -> void:
	_stop()
	_confirm.dialog_text = "%s\n%s\n\n即将用于游戏    %.3f BPM    ·    首拍 %.3f ms    ·    %d 拍\n%s\n\n请确认已试听曲头、中段与曲尾。保存后在下一局生效。" % [
		_title.text.get_basename().left(50), _saved.text, song.bpm, song.first_us * 0.001, song.beats.size(), _advice]
	_confirm.popup_centered()


func _save_confirmed() -> void:
	var error := song.save_confirmed()
	if not error.is_empty():
		_status.text = error
		return
	_show_saved()
	_status.text = "已保存到 %s    ·    下一局生效" % song.map_path()
	_status.tooltip_text = ProjectSettings.globalize_path(song.map_path())
