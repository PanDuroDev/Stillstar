class_name WaterSound
extends Node3D
## Running water near the listener: two voices follow the nearest reach of a river, one to each
## side of the ear, so that a stream sounds as wide as it is. One stands at the nearest
## waterfall. Still water is silent.

const BUS := &"Air"
const SAMPLE_INTERVAL := 0.2
## How fast the river's voice slides along its course, in metres per second.
const SLIDE_SPEED := 30.0
## Metres to each side of the ear where the two voices look for the river.
const SIDE := 9.0

@export var waterfalls_path: NodePath

var _falls := PackedVector3Array()
var _rivers: Array[AudioStreamPlayer3D] = []
var _fall: AudioStreamPlayer3D
var _river_goals := PackedVector3Array([Vector3.INF, Vector3.INF])
var _until_sample: float = 0.0


func _ready() -> void:
	# Each waterfall has its mist where the water lands.
	for mist: Node3D in get_node(waterfalls_path).find_children("Mist*", "GPUParticles3D", false, true):
		_falls.append(mist.global_position)
	for side: String in ["River", "RiverFar"]:
		var voice := _voice(&"river", -1.0, 7.0, 70.0)
		voice.name = side
		_rivers.append(voice)
	_fall = _voice(&"fall", 9.0, 16.0, 220.0)


func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	_until_sample -= delta
	if _until_sample <= 0.0:
		_until_sample = SAMPLE_INTERVAL
		_sample(camera.global_position, camera.global_basis.x)
	for index in range(_rivers.size()):
		var voice := _rivers[index]
		if voice.playing:
			voice.global_position = voice.global_position.move_toward(_river_goals[index], SLIDE_SPEED * delta)


func _sample(ear: Vector3, right: Vector3 = Vector3.RIGHT) -> void:
	var course: WaterSurface = null
	var closest := INF
	for surface: WaterSurface in get_tree().get_nodes_in_group(WaterSurface.GROUP):
		var gap := surface.nearest_on_course(ear).distance_to(ear)
		if gap < closest:
			closest = gap
			course = surface
	for index in range(_rivers.size()):
		var aside := right * (SIDE if index == 0 else -SIDE)
		_river_goals[index] = course.nearest_on_course(ear + aside) if course != null else Vector3.INF
		_place(_rivers[index], _river_goals[index], ear)
	var nearest := Vector3.INF
	for fall in _falls:
		if fall.distance_squared_to(ear) < nearest.distance_squared_to(ear):
			nearest = fall
	if _place(_fall, nearest, ear):
		_fall.global_position = nearest


## Starts or stops a voice by whether its water can be heard at all.
func _place(voice: AudioStreamPlayer3D, place: Vector3, ear: Vector3) -> bool:
	var is_heard := place.is_finite() and place.distance_to(ear) < voice.max_distance
	if is_heard and not voice.playing:
		voice.global_position = place
		# Voices that share a loop start apart, or they would be one.
		voice.play(randf() * voice.stream.get_length())
	elif not is_heard and voice.playing:
		voice.stop()
	return is_heard


func _voice(loop: StringName, volume_db: float, full_distance: float, hearing_distance: float) -> AudioStreamPlayer3D:
	var voice := AudioStreamPlayer3D.new()
	voice.name = String(loop).to_pascal_case()
	voice.stream = AreaSound.load_loop(loop)
	voice.bus = BUS
	# The loops are recorded 18 dB above their level.
	voice.volume_db = volume_db + AreaSound.LOOP_LEVEL
	voice.max_db = voice.volume_db
	voice.unit_size = full_distance
	voice.max_distance = hearing_distance
	voice.panning_strength = 0.6
	add_child(voice)
	return voice
