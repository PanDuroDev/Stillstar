class_name SoundSpace
extends Node3D
## The place around the listener, as the ear knows it. Rays feel for roofs, walls, and trees,
## and AreaSound says what lies on the ground. From this comes a share for each kind of land, and
## every sound of the world is sent, beside its own voice, to the reverb of the lands it is in.
## The echo falls off more slowly than the sound, so what is far sounds more like the land.

const LANDS: Array[StringName] = [&"open", &"snow", &"wood", &"street", &"canyon", &"indoors"]
const BUS := "Space_%s"
## Level of the send beside a sound within SoundBank.FULL_DISTANCE, in dB. The reverbs themselves
## add -1 (open), -4, 1, 5, 5, and 3 dB, so near sounds stand 18 dB over the open land and 6 over a room.
const LEVELS: Dictionary[StringName, float] = {
	&"open": -17.0, &"snow": -16.0, &"wood": -13.0, &"street": -14.5, &"canyon": -17.0, &"indoors": -9.5,
}
## The echo keeps its level this many times farther than the sound itself.
const REACH := 3.0
const VOICES := 14
## Echoes in one ear only would sound like a second source.
const PANNING := 0.8
## A share below this is not worth a voice.
const LEAST_SHARE := 0.12
const WORLD_MASK := 1
const FLAT_RAYS := 14
const HIGH_RAYS := 10
const FLAT_REACH := 45.0
const HIGH_REACH := 25.0
## The shares follow a new place within about this many seconds.
const BLEND_SECONDS := 0.8
enum Found { NOTHING, TREE, WALL, ROOF }

## What the open ground is: open or snow.
var ground: StringName = &"open"
## Walls of rock ring longer than those of a street.
var walls: StringName = &"street"
## Nothing answers under water.
var is_silent: bool = false

var _shares: Dictionary[StringName, float] = {}
var _found: Array[Found] = []
var _next_ray: int = 0
var _voices: Array[AudioStreamPlayer3D] = []
var _next_voice: int = 0


func _ready() -> void:
	_found.resize(FLAT_RAYS + HIGH_RAYS)
	_found.fill(Found.NOTHING)
	for land in LANDS:
		_shares[land] = 1.0 if land == ground else 0.0
	for _index in range(VOICES):
		var voice := AudioStreamPlayer3D.new()
		voice.max_db = 0.0
		voice.max_distance = SoundBank.HEARING_DISTANCE * 1.5
		voice.unit_size = SoundBank.FULL_DISTANCE * REACH
		voice.panning_strength = PANNING
		add_child(voice)
		_voices.append(voice)


func _physics_process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	_feel(camera.global_position)
	var wanted := _measure()
	var step := 1.0 - exp(-delta / BLEND_SECONDS)
	for land in LANDS:
		_shares[land] = lerpf(_shares[land], wanted.get(land, 0.0), step)


## One ray in each tick: the whole round takes less than half a second.
func _feel(ear: Vector3) -> void:
	var index := _next_ray
	_next_ray = (_next_ray + 1) % _found.size()
	var is_high := index >= FLAT_RAYS
	var turn := index * 2.39996
	var rise := lerpf(0.75, 1.45, float(index - FLAT_RAYS) / (HIGH_RAYS - 1)) if is_high else 0.08
	var way := Vector3(cos(turn) * cos(rise), sin(rise), sin(turn) * cos(rise))
	var query := PhysicsRayQueryParameters3D.create(ear, ear + way * (HIGH_REACH if is_high else FLAT_REACH), WORLD_MASK)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		_found[index] = Found.NOTHING
	elif hit["collider"] is CharacterBody3D:
		return
	elif TreeFeller.is_tree(hit["collider"]):
		_found[index] = Found.TREE
	elif is_high:
		_found[index] = Found.ROOF
	else:
		# A slope gives sound back upwards, and only what stands gives it back to the ear.
		_found[index] = Found.WALL if absf((hit["normal"] as Vector3).y) < 0.6 else Found.NOTHING


func _measure() -> Dictionary[StringName, float]:
	var flat := _found.slice(0, FLAT_RAYS)
	var high := _found.slice(FLAT_RAYS)
	var roof := smoothstep(0.45, 0.85, float(high.count(Found.ROOF)) / HIGH_RAYS)
	var wall := smoothstep(0.1, 0.55, float(flat.count(Found.WALL)) / FLAT_RAYS) * (1.0 - roof)
	var wood := smoothstep(0.08, 0.4, float(flat.count(Found.TREE)) / FLAT_RAYS) * (1.0 - roof) * (1.0 - wall)
	return {&"indoors": roof, walls: wall, &"wood": wood, ground: 1.0 - roof - wall - wood}


func share_of(land: StringName) -> float:
	return _shares[land]


## The land that is heard most.
func strongest() -> StringName:
	return LANDS.reduce(func(one: StringName, other: StringName) -> StringName: return other if _shares[other] > _shares[one] else one)


## Sends one sound to the lands around, each by its share, in equal power.
func send(take: AudioStream, point: Vector3, volume_db: float, pitch: float) -> void:
	if is_silent:
		return
	for land in LANDS:
		if _shares[land] < LEAST_SHARE:
			continue
		var voice := _voices[_next_voice]
		_next_voice = (_next_voice + 1) % VOICES
		voice.bus = BUS % land
		voice.stream = take
		voice.pitch_scale = pitch
		voice.global_position = point
		voice.volume_db = volume_db + LEVELS[land] + linear_to_db(sqrt(_shares[land]))
		voice.play()
