extends Control

signal song_chosen(index: int)
signal start_requested

const SMALL_SIZE := Vector2(154, 40)
const LARGE_SIZE := Vector2(192, 50)
const ROW_HEIGHT := (SMALL_SIZE.y + LARGE_SIZE.y) * 0.5
const DRAG_THRESHOLD := 6.0
const SNAP_TIME := 0.24
const NO_POINTER := -2
const MOUSE := -1
const CHECK_MARK := preload("res://assets/ui/icons/song_check.png")
const PLAY_MARK := preload("res://assets/ui/icons/song_play.png")

var _paths := PackedStringArray()
var _selected_row := 0
var _ready_to_start := false
var _scroll := 0.0
var _tween: Tween
var _pointer := NO_POINTER
var _press_position := Vector2.ZERO
var _press_scroll := 0.0
var _dragging := false

@onready var _cards: Array[Button] = [%PreviousSong, %CurrentSong, %NextSong]
@onready var current: Button = %CurrentSong


func setup(paths: PackedStringArray) -> void:
	_paths = paths
	for i in range(_cards.size()):
		_cards[i].pressed.connect(_activate_card.bind(i))
	var ring: Panel = current.get_node("%FocusRing")
	current.focus_entered.connect(ring.show)
	current.focus_exited.connect(ring.hide)
	_layout_cards(0.0)


func begin_selection() -> void:
	_ready_to_start = false
	cancel_motion()


func cancel_motion() -> void:
	_pointer = NO_POINTER
	_dragging = false
	if _tween != null:
		_tween.kill()
	_layout_cards(float(_selected_row))


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and _pointer != NO_POINTER:
		cancel_motion()


func handle_input(event: InputEvent) -> bool:
	if current.has_focus() and _pointer == NO_POINTER:
		if event.is_action_pressed(&"ui_up", true):
			_step(-1)
			return true
		if event.is_action_pressed(&"ui_down", true):
			_step(1)
			return true
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			return _pointer_button(MOUSE, event.position, event.pressed, event.canceled)
		if event.pressed and get_global_rect().has_point(event.position):
			if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
				_step(-1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
				return true
	elif event is InputEventScreenTouch:
		return _pointer_button(event.index, event.position, event.pressed, event.canceled)
	elif event is InputEventMouseMotion and _pointer == MOUSE:
		_drag_to(event.position)
		return true
	elif event is InputEventScreenDrag and event.index == _pointer:
		_drag_to(event.position)
		return true
	return false


func _pointer_button(id: int, point: Vector2, pressed: bool, canceled: bool) -> bool:
	if pressed:
		if _pointer != NO_POINTER:
			return true
		if not get_global_rect().has_point(point):
			return false
		# 在滚动途中按住时从当前画面接管，避免拖动第一帧跳回原位。
		if _tween != null:
			_tween.kill()
		_pointer = id
		_press_position = point
		_press_scroll = _scroll
		_dragging = false
		current.grab_focus()
		return true
	if id != _pointer:
		return false
	if canceled:
		_pointer = NO_POINTER
		_snap_to(_selected_row, false)
		return true
	_drag_to(point)
	_pointer = NO_POINTER
	if _dragging:
		var target := roundi(_scroll)
		_snap_to(target, target != _selected_row, true)
		return true
	if get_global_rect().has_point(point):
		for i in range(_cards.size()):
			var rect := _cards[i].get_global_rect()
			if _cards[i].visible and rect.has_point(point) and rect.has_point(_press_position):
				_activate_card(i, true)
				return true
	_snap_to(_selected_row, false)
	return true


func _drag_to(point: Vector2) -> void:
	var distance := _press_position.y - point.y
	if not _dragging:
		if absf(distance) < DRAG_THRESHOLD:
			return
		_dragging = true
	if _paths.size() < 2:
		return
	# 三首以内一次滑动切一首，长歌单可以连续滑过多首。
	var rows := distance / ROW_HEIGHT
	if _paths.size() <= 3:
		rows = clampf(rows, -1.0, 1.0)
	_layout_cards(_press_scroll + rows)


func _step(direction: int) -> void:
	if _pointer == NO_POINTER:
		_snap_to(_selected_row + direction if _paths.size() > 1 else _selected_row, true)


func _activate_card(slot: int, from_pointer := false) -> void:
	if _pointer != NO_POINTER or _paths.is_empty():
		return
	# 手指点按以画面中的卡片为准，方向键后立即确认则以滚动目标为准。
	var row := (roundi(_scroll) if from_pointer else _selected_row) + slot - 1
	if _ready_to_start and row == _selected_row:
		start_requested.emit()
	else:
		_snap_to(row, true)


func _snap_to(row: int, preview: bool, from_drag := false) -> void:
	if _tween != null:
		_tween.kill()
	_selected_row = row
	if preview:
		_ready_to_start = true
	var distance := absf(row - _scroll)
	if distance < 0.001:
		_layout_cards(float(row))
	else:
		_tween = create_tween().set_trans(Tween.TRANS_SINE)
		_tween.set_ease(Tween.EASE_OUT if from_drag else Tween.EASE_IN_OUT)
		_tween.tween_method(_layout_cards, _scroll, float(row), SNAP_TIME * clampf(distance, 0.55, 1.0))
	if preview:
		song_chosen.emit(posmod(row, _paths.size()))


func _layout_cards(scroll: float) -> void:
	_scroll = scroll
	var middle := roundi(scroll)
	for i in range(_cards.size()):
		var card := _cards[i]
		var row := middle + i - 1
		var distance := float(row) - scroll
		var gap := absf(distance)
		# 只有两首时，相邻曲目只显示一次，停稳后放在下方。
		card.visible = _paths.size() >= 3 or (_paths.size() > 0 and i == 1) or (
			_paths.size() == 2 and distance > -1.0 and distance <= 1.0
		)
		if not card.visible:
			continue
		var name_text := _paths[posmod(row, _paths.size())].get_file()
		if card.accessibility_name != name_text:
			_set_song(card, name_text)
		# 以距中心的连续距离决定尺寸。过半格后复用另一张卡，保持曲名跟随位置。
		var weight := 1.0 - smoothstep(0.0, 1.0, gap)
		card.size = SMALL_SIZE.lerp(LARGE_SIZE, weight)
		card.position = Vector2(0.0, size.y * 0.5 + distance * ROW_HEIGHT - card.size.y * 0.5)
		card.modulate.a = 1.0 - smoothstep(1.0, 1.5, gap)
		card.get_node("%Highlight").modulate.a = weight
		card.get_node("%FocusRing").modulate.a = smoothstep(0.5, 0.9, weight)
		var mark: TextureRect = card.get_node("%SelectedMark")
		mark.visible = i == 1
		if mark.visible:
			mark.texture = PLAY_MARK if _ready_to_start and row == _selected_row else CHECK_MARK
		mark.modulate.a = smoothstep(0.5, 0.9, weight)
		var title: Label = card.get_node("%Title")
		var artist: Label = card.get_node("%Artist")
		_set_font_size(title, roundi(lerpf(13.0, 17.0, weight)))
		_set_font_size(artist, roundi(lerpf(10.0, 11.0, weight)))


func _set_font_size(label: Label, pixels: int) -> void:
	if label.get_theme_font_size("font_size") != pixels:
		label.add_theme_font_size_override("font_size", pixels)


func _set_song(card: Button, display_name: String) -> void:
	var parts := display_name.split(" - ", false, 1)
	var title: Label = card.get_node("%Title")
	var artist: Label = card.get_node("%Artist")
	title.text = parts[1] if parts.size() == 2 else display_name
	artist.visible = parts.size() == 2
	artist.text = parts[0] if artist.visible else ""
	card.accessibility_name = display_name
