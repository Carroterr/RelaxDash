extends Node2D

const START_DELAY_SECONDS := 0.3
const RUN_IN_DISTANCE := 64.0
const MARK_SPACING := 64
const MARK_COLOR := Color(0.86, 0.78, 0.69)

@export var run_speed: float = 180.0
@export var jump_speed: float = 360.0
@export var gravity: float = 1000.0
@export var music_event: ChirpEvent

var road_offset := 0.0
var vertical_speed := 0.0
var music_instance: ChirpEventInstance
var _start_elapsed := 0.0

@onready var camera: Camera2D = $RunCamera
@onready var ground: Polygon2D = $RunCamera/Ground
@onready var player: Polygon2D = $Player
@onready var resting_y := player.position.y
@onready var _start_x := player.position.x


func _exit_tree() -> void:
	if music_instance != null:
		music_instance.stop(false)


func _unhandled_input(event: InputEvent) -> void:
	if _start_elapsed < START_DELAY_SECONDS:
		return
	if event.is_action_pressed(&"jump") and player.position.y == resting_y:
		vertical_speed = -jump_speed
		get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	if _start_elapsed < START_DELAY_SECONDS:
		_start_elapsed += delta
		if _start_elapsed < START_DELAY_SECONDS:
			return
		if music_event != null:
			music_instance = Chirp.play_one_shot(music_event)

	player.position.x += run_speed * delta
	var distance_run := player.position.x - _start_x
	# 起跑时镜头半速跟进，角色到达跑位后，镜头与角色同速。
	var screen_advance := clampf(distance_run * 0.5, 0.0, RUN_IN_DISTANCE)
	camera.position.x = distance_run - screen_advance
	road_offset = fposmod(camera.position.x, MARK_SPACING)
	queue_redraw()

	vertical_speed += gravity * delta
	player.position.y = minf(player.position.y + vertical_speed * delta, resting_y)
	if player.position.y == resting_y:
		vertical_speed = 0.0


func _draw() -> void:
	var mark_y := ground.position.y + 30.0
	var first_mark_x := camera.position.x - road_offset
	for mark_x in range(0, 360 + MARK_SPACING, MARK_SPACING):
		var start := Vector2(first_mark_x + mark_x, mark_y)
		draw_line(start, start + Vector2(24.0, 0.0), MARK_COLOR, 3.0)
