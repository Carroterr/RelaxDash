extends Node2D

const MARK_SPACING := 64
const MARK_COLOR := Color(0.86, 0.78, 0.69)

@export var run_speed: float = 180.0
@export var jump_speed: float = 360.0
@export var gravity: float = 1000.0
@export var music_event: ChirpEvent

var road_offset := 0.0
var vertical_speed := 0.0
var music_instance: ChirpEventInstance

@onready var ground: Polygon2D = $Ground
@onready var player: Polygon2D = $Player
@onready var resting_y := player.position.y


func _ready() -> void:
	if music_event != null:
		music_instance = Chirp.play_one_shot(music_event)


func _exit_tree() -> void:
	if music_instance != null:
		music_instance.stop(false)


func _physics_process(delta: float) -> void:
	# 角色留在画面左侧，地面标线向左滚动。
	road_offset = fposmod(road_offset + run_speed * delta, MARK_SPACING)
	queue_redraw()

	if player.position.y == resting_y:
		vertical_speed = 0.0
		if Input.is_action_just_pressed("jump"):
			vertical_speed = -jump_speed

	vertical_speed += gravity * delta
	player.position.y = minf(player.position.y + vertical_speed * delta, resting_y)


func _draw() -> void:
	var mark_y := ground.position.y + 30.0
	for mark_x in range(0, 360 + MARK_SPACING, MARK_SPACING):
		var start := Vector2(mark_x - road_offset, mark_y)
		draw_line(start, start + Vector2(24.0, 0.0), MARK_COLOR, 3.0)
