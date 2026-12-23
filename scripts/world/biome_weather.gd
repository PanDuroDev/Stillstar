class_name BiomeWeather
extends Node3D
## Follows the camera with falling snow over the snowfields and blowing sand over the desert,
## and tints the distance haze to match.

const SNOW_LAYER := 3
const SAND_LAYER := 4
const RED_ROCK_LAYER := 5
const SAMPLE_INTERVAL := 0.4
const FADE_SPEED := 0.5

@export var terrain_path: NodePath
@export var world_environment_path: NodePath
@export var underwater_view_path: NodePath
## Sand west of this line is a beach, not the desert.
@export var desert_west_edge := 540.0
@export var snow_haze := Color(0.82, 0.9, 0.98)
@export var desert_haze := Color(0.86, 0.87, 0.84)

var _snow := 0.0
var _sand := 0.0
var _target_snow := 0.0
var _target_sand := 0.0
var _until_sample := 0.0
var _clear_haze: Color

@onready var _snowfall: GPUParticles3D = $Snowfall
@onready var _dust: GPUParticles3D = $Dust
@onready var _environment: Environment = (get_node(world_environment_path) as WorldEnvironment).environment


func _ready() -> void:
	_clear_haze = _environment.fog_light_color
	_apply()


func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	global_position = camera.global_position
	_until_sample -= delta
	if _until_sample <= 0.0:
		_until_sample = SAMPLE_INTERVAL
		_sample_ground()
	var snow := move_toward(_snow, _target_snow, delta * FADE_SPEED)
	var sand := move_toward(_sand, _target_sand, delta * FADE_SPEED)
	if snow != _snow or sand != _sand:
		_snow = snow
		_sand = sand
		_apply()


func _sample_ground() -> void:
	_target_snow = 0.0
	_target_sand = 0.0
	var underwater := get_node_or_null(underwater_view_path) as UnderwaterView
	var terrain := get_node_or_null(terrain_path)
	if terrain == null or (underwater != null and underwater.is_submerged()):
		return
	# Base layer in x, overlay layer in y, and the overlay's share in z.
	var ground: Vector3 = (terrain.get("data") as Object).call("get_texture_id", global_position)
	if is_nan(ground.x):
		return
	_target_snow = _share(ground, SNOW_LAYER)
	if global_position.x > desert_west_edge:
		_target_sand = maxf(_share(ground, SAND_LAYER), _share(ground, RED_ROCK_LAYER))


static func _share(ground: Vector3, layer: int) -> float:
	var base := 1.0 - ground.z if int(ground.x) == layer else 0.0
	return base + (ground.z if int(ground.y) == layer else 0.0)


func _apply() -> void:
	for pair in [[_snowfall, _snow], [_dust, _sand]]:
		var particles: GPUParticles3D = pair[0]
		particles.emitting = pair[1] > 0.02
		particles.amount_ratio = maxf(pair[1], 0.02)
	_environment.fog_light_color = _clear_haze.lerp(snow_haze, _snow).lerp(desert_haze, _sand)
