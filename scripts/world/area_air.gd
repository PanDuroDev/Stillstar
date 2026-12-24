class_name AreaAir
extends Node3D
## Small things adrift around the camera: pollen and leaves over grass, ash over ruined
## cities. BiomeWeather does the same for snow and sand.

const SAMPLE_INTERVAL := 0.4
const FADE_SPEED := 0.6
const GROUND_DEPTH := 60.0
## Grass seen from higher up than this has no pollen around the camera.
const POLLEN_CEILING := 25.0

@export var underwater_view_path: NodePath

var _green := 0.0
var _ash := 0.0
var _target_green := 0.0
var _target_ash := 0.0
var _until_sample := 0.0

@onready var _pollen: GPUParticles3D = $Pollen
@onready var _leaves: GPUParticles3D = $Leaves
@onready var _ashfall: GPUParticles3D = $Ash


func _ready() -> void:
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
	var green := move_toward(_green, _target_green, delta * FADE_SPEED)
	var ash := move_toward(_ash, _target_ash, delta * FADE_SPEED)
	if green != _green or ash != _ash:
		_green = green
		_ash = ash
		_apply()


func _sample_ground() -> void:
	_target_green = 0.0
	_target_ash = 0.0
	var underwater := get_node_or_null(underwater_view_path) as UnderwaterView
	if underwater != null and underwater.is_submerged():
		return
	if AreaTracker.city_at(get_tree(), global_position) != null:
		_target_ash = 1.0
		return
	var ground := GroundKind.below(self, global_position, GROUND_DEPTH)
	if ground.is_empty():
		return
	var place: Vector3 = ground["position"]
	var kind := GroundKind.of_surface(get_tree(), ground["collider"], place)
	if kind == GroundKind.Kind.CONCRETE:
		_target_ash = 1.0
	elif kind == GroundKind.Kind.GRASS and global_position.y - place.y < POLLEN_CEILING:
		_target_green = 1.0


func _apply() -> void:
	for pair in [[_pollen, _green], [_leaves, _green], [_ashfall, _ash]]:
		var particles: GPUParticles3D = pair[0]
		particles.emitting = pair[1] > 0.02
		particles.amount_ratio = maxf(pair[1], 0.02)
