extends Control

const Runner := preload("res://demo/runner_demo.gd")
const PauseSettings := preload("res://demo/pause_settings.gd")
const SongPicker := preload("res://demo/song_picker.gd")
const SongTransition := preload("res://demo/song_transition.gd")
const RUNNER_SCENE := preload("res://demo/runner_demo.tscn")
const MUSIC_PATH_PREFIX := "event:/Music/"
const FIRST_RUN_DELAY_SECONDS := 1.0
const PANEL_GAP := 8.0
const PANEL_LIFT := 28.0
const PANEL_ANIMATION_TIME := 0.26
const MENU_FADE_TIME := 0.24
const PREVIEW_DURATION := 12.0

var settings_path := "user://relaxdash.cfg"
var _preferences := ConfigFile.new()
var _qte_enabled := false
var _previous_quit_on_back := true
var _runner: Runner
var _menu_music_instance: ChirpEventInstance
var _fading_music_instance: ChirpEventInstance
var _song_paths := PackedStringArray()
var _selected_song_index := 0
var _song_panel_open := false
var _song_panel_progress := 0.0
var _song_panel_tween: Tween
var _pause_after_transition := false

@onready var _menu: Control = %Menu
@onready var _paper: TextureRect = %Paper
@onready var _pause_overlay: TextureRect = %PauseOverlay
@onready var _play_button: Button = %PlayButton
@onready var _pause_button: Button = %PauseButton
@onready var _settings: PauseSettings = %Settings
@onready var _settings_button: Button = _settings.get_node("%SettingsButton")
@onready var _songs_button: Button = %SongsButton
@onready var _song_panel: SongPicker = %SongPanel
@onready var _transition: SongTransition = %SongTransition
@onready var _preview_timer: Timer = $PreviewTimer
@onready var _result: TextureRect = %Result
@onready var _total: Label = %Total
@onready var _again: Button = %Again
@onready var _back: Button = %Back


func _ready() -> void:
	_setup_settings()
	_build_song_list()
	_set_song_panel_progress(0.0)
	_play_button.pressed.connect(_start_run)
	_again.pressed.connect(_start_run)
	_back.pressed.connect(_return_to_menu)
	_pause_button.toggled.connect(_set_paused)
	_songs_button.toggled.connect(_set_song_panel_open)
	_preview_timer.timeout.connect(_fade_out_menu_music)
	_play_button.disabled = _song_paths.is_empty()
	_songs_button.disabled = _song_paths.is_empty()
	if not _song_paths.is_empty():
		var first_song := Chirp.events.get_event(_song_paths[0])
		if first_song != null:
			_switch_level(first_song, false, FIRST_RUN_DELAY_SECONDS)
			_runner.start_on_skates = "--skates" in OS.get_cmdline_user_args()
			_pause_button.grab_focus()
			return
	_focus_home()


func _setup_settings() -> void:
	if FileAccess.file_exists(settings_path) and _preferences.load(settings_path) != OK:
		push_warning("无法读取游玩设置，QTE 提示默认关闭。")
	var stored: Variant = _preferences.get_value("gameplay", "qte_hints", false)
	_qte_enabled = stored is bool and stored
	_settings.set_qte_enabled(_qte_enabled)
	_settings.qte_changed.connect(_set_qte_enabled)
	_settings.opened.connect(_on_settings_opened)
	_settings.closed.connect(_on_settings_closed)
	_pause_button.focus_neighbor_right = _pause_button.get_path_to(_settings_button)
	_settings_button.focus_neighbor_left = _settings_button.get_path_to(_pause_button)
	_settings_button.focus_neighbor_bottom = _settings_button.get_path_to(_songs_button)


func _set_qte_enabled(enabled: bool) -> void:
	_qte_enabled = enabled
	if _runner != null:
		_runner.qte_enabled = enabled
	_preferences.set_value("gameplay", "qte_hints", enabled)
	if _preferences.save(settings_path) != OK:
		push_warning("设置仅在本次运行中生效，无法保存到 " + settings_path)


func _on_settings_opened() -> void:
	# 保持原来的选曲和展开状态，阻止多指、滚轮和键盘操作落到弹窗后面。
	_song_panel.cancel_motion()
	_fade_out_menu_music()
	_menu.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	_pause_button.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	_menu.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	_pause_button.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	_previous_quit_on_back = get_tree().quit_on_go_back
	get_tree().quit_on_go_back = false


func _on_settings_closed() -> void:
	get_tree().quit_on_go_back = _previous_quit_on_back
	_menu.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	_pause_button.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	_menu.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED
	_pause_button.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED


func _notification(what: int) -> void:
	if not is_node_ready():
		return
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and _settings.is_open():
		_settings.close_panel.call_deferred()
		return
	if what not in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT]:
		return
	if _transition.visible:
		_pause_after_transition = true
	elif _runner != null and not _runner.ended:
		_pause_button.button_pressed = true
		_fade_out_menu_music()


func _exit_tree() -> void:
	if is_instance_valid(_settings) and _settings.is_open():
		get_tree().quit_on_go_back = _previous_quit_on_back
	if _menu_music_instance != null:
		_menu_music_instance.stop(false)
	if _fading_music_instance != null:
		_fading_music_instance.stop(false)


func _input(event: InputEvent) -> void:
	if _transition.visible:
		get_viewport().set_input_as_handled()
		return
	if _settings.is_open():
		if event.is_action_pressed(&"ui_cancel"):
			get_viewport().set_input_as_handled()
			_settings.close_panel()
		return
	if not _song_panel_open:
		return
	if _song_panel.handle_input(event):
		get_viewport().set_input_as_handled()
		return

	var point: Vector2
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		point = event.position
	elif event is InputEventScreenTouch and event.pressed:
		point = event.position
	else:
		return
	if _settings.visible and _settings_button.get_global_rect().has_point(point):
		return
	if not _songs_button.get_global_rect().has_point(point):
		_set_song_panel_open(false)


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"ui_cancel"):
		return
	if _song_panel_open:
		get_viewport().set_input_as_handled()
		_set_song_panel_open(false)
	elif _runner != null:
		get_viewport().set_input_as_handled()
		_return_to_menu()


func _build_song_list() -> void:
	for path in Chirp.events.get_event_paths():
		if path.begins_with(MUSIC_PATH_PREFIX):
			_song_paths.append(path)
	_song_paths.sort()
	_song_panel.setup(_song_paths)
	_song_panel.song_chosen.connect(_choose_song)
	_song_panel.start_requested.connect(_start_run)


func _choose_song(index: int) -> void:
	_selected_song_index = index
	_song_panel.current.grab_focus()
	_play_preview()


func _play_preview() -> void:
	var music_event := Chirp.events.get_event(_song_paths[_selected_song_index])
	if music_event == null:
		_fade_out_menu_music()
		return

	# 隔离菜单音乐和跑酷的冷却与音轨选取状态。
	var menu_event := music_event.duplicate(true) as ChirpEvent
	menu_event.cooldown = 0.0
	menu_event.envelope = ChirpEnvelope.new()
	menu_event.envelope.attack = MENU_FADE_TIME
	menu_event.envelope.release = MENU_FADE_TIME

	# 只在新曲开始时淘汰最早的试听，收起歌单时让两首歌都淡出。
	_fade_out_menu_music()
	if _fading_music_instance != null:
		_fading_music_instance.stop(false)
	_fading_music_instance = _menu_music_instance
	_menu_music_instance = Chirp.play_one_shot(menu_event)
	if _menu_music_instance == null:
		return
	_menu_music_instance.stopped.connect(
		_on_menu_music_stopped.bind(_menu_music_instance), CONNECT_ONE_SHOT
	)
	if menu_event.sheet_mode == ChirpEvent.SheetMode.TIMELINE:
		var start_seconds := float(menu_event.get_meta(&"preview_start_seconds", 0.0))
		if start_seconds > 0.0:
			_menu_music_instance.set_timeline_position(start_seconds)
	# 淡出计入试听时长。
	_preview_timer.start(PREVIEW_DURATION - MENU_FADE_TIME)


func _fade_out_menu_music() -> void:
	_preview_timer.stop()
	if _menu_music_instance != null:
		_menu_music_instance.stop()


func _on_menu_music_stopped(instance: ChirpEventInstance) -> void:
	if instance == _fading_music_instance:
		_fading_music_instance = null
	elif instance == _menu_music_instance:
		_menu_music_instance = null
		_preview_timer.stop()
	_resume_when_quiet()


func _set_song_panel_open(open: bool) -> void:
	if open == _song_panel_open:
		return
	_song_panel_open = open
	_songs_button.set_pressed_no_signal(open)
	_songs_button.accessibility_name = "收起歌单" if open else "选歌"
	if _song_panel_tween != null:
		_song_panel_tween.kill()
	if open:
		_song_panel.begin_selection()
		_song_panel.show()
		_song_panel.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
		_song_panel.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED
		_song_panel.current.grab_focus()
		_songs_button.focus_neighbor_top = _songs_button.get_path_to(_song_panel.current)
	else:
		var focused := get_viewport().gui_get_focus_owner()
		if focused != null and _song_panel.is_ancestor_of(focused):
			_songs_button.grab_focus()
		_songs_button.focus_neighbor_top = _songs_button.focus_neighbor_right
		_song_panel.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
		_song_panel.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
		_song_panel.cancel_motion()
		_fade_out_menu_music()

	_song_panel_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_song_panel_tween.tween_method(
		_set_song_panel_progress, _song_panel_progress, 1.0 if open else 0.0, PANEL_ANIMATION_TIME
	)
	if not open:
		_song_panel_tween.tween_callback(_song_panel.hide)


func _set_song_panel_progress(progress: float) -> void:
	_song_panel_progress = progress
	_song_panel.modulate.a = progress
	_song_panel.position.y = roundf(
		_songs_button.position.y - _song_panel.size.y - PANEL_GAP + (1.0 - progress) * PANEL_LIFT
	)


func _start_run(keep_progress := false) -> void:
	if _transition.visible or _settings.is_open() or _song_paths.is_empty():
		return
	var music_event := Chirp.events.get_event(_song_paths[_selected_song_index])
	if music_event == null:
		return
	_set_song_panel_open(false)
	_fade_out_menu_music()
	await _transition.play(_switch_level.bind(music_event, keep_progress), Runner.START_DELAY_SECONDS)
	if _pause_after_transition:
		_pause_after_transition = false
		_pause_button.button_pressed = true
		return
	if keep_progress:
		_resume_when_quiet()
	_pause_button.grab_focus()


func _switch_level(
	music_event: ChirpEvent, keep_progress: bool, start_delay := Runner.START_DELAY_SECONDS
) -> void:
	_settings.hide()
	_menu.hide()
	_result.hide()
	_pause_button.set_pressed_no_signal(false)
	_pause_button.accessibility_name = "暂停"
	_pause_button.show()
	if keep_progress:
		return
	if _runner != null:
		_remove_runner()
	_runner = RUNNER_SCENE.instantiate() as Runner
	_runner.qte_enabled = _qte_enabled
	_runner.music_event = music_event
	_runner.start_delay_seconds = start_delay
	_runner.finished.connect(_show_result, CONNECT_ONE_SHOT)
	add_child(_runner)


func _show_result(score: int) -> void:
	_settings.hide()
	_pause_button.hide()
	_menu.hide()
	_total.text = str(score)
	_result.show()
	_again.grab_focus()


func _set_paused(paused: bool) -> void:
	if _runner == null or _runner.ended:
		return
	if not paused:
		_settings.close_panel()
		_settings.hide()
	_pause_button.accessibility_name = "继续" if paused else "暂停"
	if paused:
		_runner.pause_run()
		if _runner.ended:
			return
		_show_menu(_pause_button)
		_set_song_panel_open(true)
	elif _runner.music_event != Chirp.events.get_event(_song_paths[_selected_song_index]):
		# 复用已暂停的跑道，按新曲从地面开始，并清空本局分数。
		_start_run(true)
	else:
		_set_song_panel_open(false)
		_menu.hide()
		_resume_when_quiet()
		_pause_button.grab_focus()


func _resume_when_quiet() -> void:
	# 试听淡出完毕再恢复跑酷，避免原曲与试听重叠。
	if _transition.visible or _runner == null or not _runner.is_inside_tree():
		return
	if _runner.ended or _runner.is_physics_processing() or _pause_button.button_pressed:
		return
	if _menu_music_instance == null and _fading_music_instance == null:
		_runner.resume_run(Chirp.events.get_event(_song_paths[_selected_song_index]))


func _show_menu(primary: Button) -> void:
	_play_button.visible = primary == _play_button
	_paper.visible = _play_button.visible
	_pause_overlay.visible = not _play_button.visible
	_settings.visible = _pause_overlay.visible
	_songs_button.focus_neighbor_right = _songs_button.get_path_to(primary)
	_songs_button.focus_neighbor_top = _songs_button.focus_neighbor_right
	_song_panel.current.focus_neighbor_right = _song_panel.current.get_path_to(primary)
	_menu.show()


func _remove_runner() -> void:
	remove_child(_runner)
	_runner.queue_free()
	_runner = null


func _return_to_menu() -> void:
	if _runner == null or _transition.visible:
		return
	_result.hide()
	_remove_runner()
	_pause_button.hide()
	_pause_button.set_pressed_no_signal(false)
	_pause_button.accessibility_name = "暂停"
	_show_menu(_play_button)
	_focus_home()


func _focus_home() -> void:
	if _play_button.disabled:
		_songs_button.grab_focus()
	else:
		_play_button.grab_focus()
