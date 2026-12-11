extends Control

const Runner := preload("res://demo/runner_demo.gd")
const RUNNER_SCENE := preload("res://demo/runner_demo.tscn")
const SONG_CARD := preload("res://demo/song_card.tscn")
const MUSIC_PATH_PREFIX := "event:/Music/"
const SLIDE_TIME := 0.25

var _runner: Runner
var _menu_music_instance: ChirpEventInstance
var _selected_card: Button
var _selected_song_path := ""
var _drawer_open := false
var _drawer_progress := 0.0
var _drawer_tween: Tween

@onready var _menu: Control = %Menu
@onready var _home: Control = %Home
@onready var _play_button: Button = %PlayButton
@onready var _songs_button: Button = %SongsButton
@onready var _overlay: Control = %SongOverlay
@onready var _shade: ColorRect = %Shade
@onready var _drawer: Panel = %Drawer
@onready var _close_button: Button = %CloseSongsButton
@onready var _song_list: VBoxContainer = %SongList
@onready var _preview_timer: Timer = $PreviewTimer


func _ready() -> void:
	_build_song_list()
	_set_drawer_progress(0.0)
	_drawer.resized.connect(func() -> void: _set_drawer_progress(_drawer_progress))
	_play_button.pressed.connect(_start_run)
	_songs_button.pressed.connect(_set_drawer_open.bind(true))
	_close_button.pressed.connect(_set_drawer_open.bind(false))
	%OutsideButton.pressed.connect(_set_drawer_open.bind(false))
	_preview_timer.timeout.connect(_stop_menu_music)
	_play_button.disabled = _selected_card == null
	_focus_home()
	if _selected_card != null:
		_play_menu_music()


func _exit_tree() -> void:
	_stop_menu_music()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"ui_cancel"):
		return
	if _runner != null:
		get_viewport().set_input_as_handled()
		_return_to_menu()
	elif _drawer_open:
		get_viewport().set_input_as_handled()
		_set_drawer_open(false)


func _build_song_list() -> void:
	var paths := Chirp.events.get_event_paths()
	paths.sort()
	var group := ButtonGroup.new()
	var previous := _close_button
	for path in paths:
		if not path.begins_with(MUSIC_PATH_PREFIX):
			continue
		var card := SONG_CARD.instantiate() as Button
		var display_name := path.get_file()
		var name_parts := display_name.split(" - ", false, 1)
		var title: Label = card.get_node("%Title")
		var artist: Label = card.get_node("%Artist")
		var check: Label = card.get_node("%SelectedMark")
		title.text = display_name
		if name_parts.size() == 2:
			title.text = name_parts[1]
			artist.text = name_parts[0]
			artist.show()
		card.accessibility_name = display_name
		card.button_group = group
		card.toggled.connect(check.set_visible)
		card.pressed.connect(_select_song.bind(card, path))
		_song_list.add_child(card)
		card.focus_neighbor_top = card.get_path_to(previous)
		previous.focus_neighbor_bottom = previous.get_path_to(card)
		card.focus_previous = card.get_path_to(previous)
		previous.focus_next = previous.get_path_to(card)
		previous = card
		if _selected_card == null:
			card.button_pressed = true
			_select_song(card, path)

	previous.focus_neighbor_bottom = previous.get_path_to(_close_button)
	_close_button.focus_neighbor_top = _close_button.get_path_to(previous)
	previous.focus_next = previous.get_path_to(_close_button)
	_close_button.focus_previous = _close_button.get_path_to(previous)


func _select_song(card: Button, path: String) -> void:
	_selected_card = card
	_selected_song_path = path
	if _drawer_open:
		_start_preview()


func _play_menu_music() -> void:
	_stop_menu_music()
	var music_event := Chirp.events.get_event(_selected_song_path)
	if music_event == null:
		return

	# 隔离菜单音乐和跑酷的冷却与音轨选取状态。
	var menu_event := music_event.duplicate(true) as ChirpEvent
	menu_event.cooldown = 0.0
	_menu_music_instance = Chirp.play_one_shot(menu_event)


func _start_preview() -> void:
	_play_menu_music()
	if _menu_music_instance == null:
		return
	var menu_event := _menu_music_instance.get_event()
	if menu_event.sheet_mode == ChirpEvent.SheetMode.TIMELINE:
		var start_seconds := float(menu_event.get_meta(&"preview_start_seconds", 0.0))
		if start_seconds > 0.0:
			_menu_music_instance.set_timeline_position(start_seconds)
	_preview_timer.start()


func _stop_menu_music() -> void:
	if _menu_music_instance == null:
		return
	_preview_timer.stop()
	_menu_music_instance.stop(false)
	_menu_music_instance = null


func _set_drawer_open(open: bool) -> void:
	if open == _drawer_open:
		return
	_drawer_open = open
	if _drawer_tween != null:
		_drawer_tween.kill()
	if open:
		_home.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
		_overlay.show()
		if _selected_card != null:
			_selected_card.grab_focus()
		else:
			_close_button.grab_focus()

	_drawer_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_drawer_tween.tween_method(_set_drawer_progress, _drawer_progress, 1.0 if open else 0.0, SLIDE_TIME)
	if not open:
		_stop_menu_music()
		_drawer_tween.tween_callback(_finish_closing_drawer)


func _set_drawer_progress(progress: float) -> void:
	_drawer_progress = progress
	_drawer.position.x = lerpf(-_drawer.size.x - 6.0, 0.0, progress)
	_shade.modulate.a = progress


func _finish_closing_drawer() -> void:
	_overlay.hide()
	_home.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	_songs_button.grab_focus()


func _start_run() -> void:
	if _runner != null or _overlay.visible or _selected_song_path.is_empty():
		return
	var music_event := Chirp.events.get_event(_selected_song_path)
	if music_event == null:
		return
	_stop_menu_music()
	_runner = RUNNER_SCENE.instantiate() as Runner
	_runner.music_event = music_event
	_menu.hide()
	add_child(_runner)


func _return_to_menu() -> void:
	remove_child(_runner)
	_runner.queue_free()
	_runner = null
	_menu.show()
	_focus_home()


func _focus_home() -> void:
	if _play_button.disabled:
		_songs_button.grab_focus()
	else:
		_play_button.grab_focus()
