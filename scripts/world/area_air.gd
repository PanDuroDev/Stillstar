class_name AreaAir
extends Node3D
## Small things adrift around the camera: pollen and leaves over grass, ash over ruined
## cities. Spring lets petals fall and autumn many leaves, rain clears the air, and on warm
## nights the pollen glows as fireflies. BiomeWeather does the same for snow and sand.

const SAMPLE_INTERVAL := 0.4
const FADE_SPEED := 0.6
const GROUND_DEPTH := 60.0
## Grass seen from higher up than this has no pollen around the camera.
const POLLEN_CEILING := 25.0
## Two tones of what drifts by, as summer begins and at the height of each season of DayClock.
const LEAF_TONES: Array[Color] = [Color(0.48, 0.7, 0.26), Color(0.86, 0.84, 0.4)]
const SEASON_TONES: Array[Array] = [
	[Color(1.0, 0.72, 0.82), Color(1.0, 0.9, 0.94)], [Color(0.42, 0.62, 0.22), Color(0.7, 0.76, 0.34)],
	[Color(0.86, 0.3, 0.12), Color(0.98, 0.74, 0.2)], [Color(0.45, 0.33, 0.24), Color(0.62, 0.5, 0.38)],
]
## The share of all leaves that drift by when no season sheds them.
const FEW_LEAVES := 0.4
const FIREFLY := Color(0.85, 1.0, 0.35, 1.0)

@export var underwater_view_path: NodePath
@export var clock_path: NodePath
@export var weather_path: NodePath

var _green := 0.0
var _ash := 0.0
var _target_green := 0.0
var _target_ash := 0.0
var _until_sample := 0.0
var _painted_seasons := Vector4.INF

@onready var _pollen: GPUParticles3D = $Pollen
@onready var _leaves: GPUParticles3D = $Leaves
@onready var _ashfall: GPUParticles3D = $Ash
@onready var _clock: DayClock = get_node(clock_path) as DayClock
@onready var _weather: BiomeWeather = get_node(weather_path) as BiomeWeather
@onready var _pollen_paint := (_pollen.draw_pass_1 as QuadMesh).material as StandardMaterial3D
## Shared by the ash and the desert's sand.
@onready var _ash_paint := (_ashfall.draw_pass_1 as QuadMesh).material as StandardMaterial3D
@onready var _leaf_tones := ((_leaves.process_material as ParticleProcessMaterial).color_initial_ramp as GradientTexture1D).gradient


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
	_green = green
	_ash = ash
	_follow_season()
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
	var seasons := _clock.seasons()
	var is_open := 1.0 - minf((_weather.rain + _weather.snowfall) * 3.0, 1.0)
	var shed := lerpf(FEW_LEAVES, 1.0, maxf(seasons.x * 0.7, seasons.z)) * (1.0 - 0.8 * seasons.w)
	var pollen := _green * is_open * (1.0 - seasons.w) * lerpf(1.0, 0.3 * (1.0 - seasons.z), _clock.night())
	for pair in [[_pollen, pollen], [_leaves, _green * shed], [_ashfall, _ash]]:
		var particles: GPUParticles3D = pair[0]
		particles.emitting = pair[1] > 0.02
		particles.amount_ratio = maxf(pair[1], 0.02)


## Repaints the drifting things only when the season or the night has moved on a little.
func _follow_season() -> void:
	var tint := DayPalette.at(_clock.hour).tint
	var night := _clock.night()
	_pollen_paint.albedo_color = tint.lerp(FIREFLY, night)
	_ash_paint.albedo_color = tint
	var seasons := _clock.seasons()
	if (seasons - _painted_seasons).length() < 0.02:
		return
	_painted_seasons = seasons
	for tone in range(LEAF_TONES.size()):
		var color := LEAF_TONES[tone]
		for season in range(SEASON_TONES.size()):
			color = color.lerp(SEASON_TONES[season][tone], seasons[season])
		_leaf_tones.set_color(tone, color)
