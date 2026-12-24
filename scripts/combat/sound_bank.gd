class_name SoundBank
extends Node3D
## Plays the short sounds of the world. A sound is a set of takes, <name>_1.wav, <name>_2.wav
## and on, and the same take never plays twice in a row.

const FOLDER := "res://assets/audio/combat/%s_%d.wav"
const VOICES := 28

## What a sound is worth when many want to be heard, the least first. Each rank has a bus and a
## number of voices of its own, so a crowd of enemies can never use up those of the player.
enum Rank { STEP, WORLD, ENEMY, PLAYER, WARNING }

const BUSES: Array[StringName] = [&"World", &"World", &"Enemies", &"Player", &"Warning"]
const RANK_VOICES: Array[int] = [4, 9, 9, 10, 5]
const MOST_TAKES := 8
## Pitch and level drift this far from the file, so that repeats sound alive.
const PITCH_DRIFT := 1.045
const LEVEL_DRIFT_DB := 1.2
## The same sound from several targets of one blow is heard once.
const ECHO_MSEC := 35
## Full level within about the camera's own distance, then half for each doubling.
const FULL_DISTANCE := 7.0
const HEARING_DISTANCE := 110.0
## The project pans at half strength; with this, a sound beside the listener is nearly in one ear.
const PANNING := 1.6
## A warning keeps its level farther.
const WARNING_DISTANCE := 12.0

## Loud sounds come back from the land around them: the level of their return, in dB.
const RETURNS: Dictionary[StringName, float] = {
	&"slam": 2.0, &"break": 0.0, &"pistol_shot": 0.0, &"rifle_shot": -4.0, &"sniper_shot": 3.0, &"hit_heavy": -7.0,
	&"saw_hit_heavy": -7.0, &"ultimate_saw": -3.0, &"ultimate_gun": -3.0, &"verdict_slam": 0.0, &"hook_slam": -1.0,
	&"kiln_blast": 1.0, &"kiln_shot": -3.0, &"rasp_shot": -6.0, &"quill_shot": -9.0, &"knell_hit": -6.0,
	&"stone_break": -5.0, &"tree_fall": -3.0, &"tree_crack": -7.0, &"parry": -7.0, &"ultimate": -3.0,
}
## Automatic fire renews its return only this often.
const RETURN_MSEC := 180

## The place around the listener.
var space := SoundSpace.new()

## Files on their way from the disk, and those that arrived and are kept.
var _coming: PackedStringArray = []
var _kept: Array[Resource] = []
var _takes: Dictionary[StringName, AudioStream] = {}
var _last_played: Dictionary[StringName, int] = {}
var _voices: Array[AudioStreamPlayer3D] = []
var _ranks: Array[Rank] = []
var _began: Array[int] = []
## What a voice follows as it plays: a function that says where.
var _paths: Array[Callable] = []
var _last_take: Dictionary[StringName, int] = {}
var _return_voices: Array[AudioStreamPlayer] = []
var _next_return: int = 0
var _last_return: int = -RETURN_MSEC


func _ready() -> void:
	space.name = "Space"
	add_child(space)
	_fetch_all()
	for _index in range(VOICES):
		var voice := AudioStreamPlayer3D.new()
		# The default lets close sounds rise 3 dB above their mix.
		voice.max_db = 0.0
		voice.max_distance = HEARING_DISTANCE
		voice.panning_strength = PANNING
		add_child(voice)
		_voices.append(voice)
		_ranks.append(Rank.STEP)
		_began.append(0)
		_paths.append(Callable())
	for _index in range(4):
		# From all around the listener, so not from a point.
		var voice := AudioStreamPlayer.new()
		voice.bus = BUSES[Rank.WORLD]
		add_child(voice)
		_return_voices.append(voice)


## Reads every sound in the background as the world opens. Reading one when it is first needed
## would hold the picture for up to three frames, in the very moment of a blow.
func _fetch_all() -> void:
	var folder := FOLDER.get_base_dir()
	for file in ResourceLoader.list_directory(folder):
		if file.ends_with(".wav"):
			var path := folder.path_join(file)
			if ResourceLoader.load_threaded_request(path) == OK:
				_coming.append(path)


func _process(_delta: float) -> void:
	for index in range(_coming.size() - 1, -1, -1):
		if ResourceLoader.load_threaded_get_status(_coming[index]) != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			_kept.append(ResourceLoader.load_threaded_get(_coming[index]))
			_coming.remove_at(index)
	for index in range(VOICES):
		if _paths[index].is_valid() and _voices[index].playing:
			_voices[index].global_position = _paths[index].call()


## Null when nobody would hear it: there is no such sound, it is the echo of one that began this
## moment, or everything of its rank sounds nearer.
func play(sound: StringName, point: Vector3, volume_db: float = 0.0, rank := Rank.WORLD, pitch: float = 1.0) -> AudioStreamPlayer3D:
	var stream := _next_take(sound)
	var now := Time.get_ticks_msec()
	# Two warnings at once come from two enemies, and the player needs both.
	if stream == null or (rank != Rank.WARNING and now - _last_played.get(sound, -ECHO_MSEC) < ECHO_MSEC):
		return null
	var index := _find_voice(rank, point)
	if index < 0:
		return null
	_last_played[sound] = now
	pitch *= PITCH_DRIFT ** randf_range(-1.0, 1.0)
	volume_db += randf_range(-LEVEL_DRIFT_DB, 0.0)
	_paths[index] = Callable()
	_ranks[index] = rank
	_began[index] = now
	var voice := _voices[index]
	voice.bus = BUSES[rank]
	voice.unit_size = WARNING_DISTANCE if rank == Rank.WARNING else FULL_DISTANCE
	voice.pitch_scale = pitch
	voice.stream = stream
	voice.global_position = point
	voice.volume_db = volume_db
	# A louder call may reach past the ceiling of its file's level.
	voice.max_db = maxf(volume_db, 0.0)
	voice.play()
	space.send(stream, point, volume_db, pitch)
	if RETURNS.has(sound):
		_answer(point, volume_db + RETURNS[sound], now)
	return voice


## Lets a sound move with what makes it: a blade, a body.
func follow(voice: AudioStreamPlayer3D, path: Callable) -> void:
	if voice != null:
		_paths[_voices.find(voice)] = path


## The echo must be of the same take as the sound, so the bank chooses and not the stream.
func _next_take(sound: StringName) -> AudioStream:
	var takes := takes_of(sound) as AudioStreamRandomizer
	if takes == null:
		return null
	var last: int = _last_take.get(sound, -1)
	var count := takes.streams_count
	var next := randi_range(0, count - 1) if last < 0 or count == 1 else (last + randi_range(1, count - 1)) % count
	_last_take[sound] = next
	return takes.get_stream(next)


## The land answers a loud sound. A far sound is quieter, but so is its return.
func _answer(point: Vector3, volume_db: float, now: int) -> void:
	if space.is_silent or now - _last_return < RETURN_MSEC:
		return
	_last_return = now
	var camera := get_viewport().get_camera_3d()
	var distance := camera.global_position.distance_to(point) if camera != null else 0.0
	var voice := _return_voices[_next_return]
	_next_return = (_next_return + 1) % _return_voices.size()
	voice.stream = takes_of("tail_" + space.strongest())
	voice.volume_db = volume_db + linear_to_db(FULL_DISTANCE / maxf(distance, FULL_DISTANCE)) * 0.5
	voice.play()


func takes_of(sound: StringName) -> AudioStream:
	if not _takes.has(sound):
		_takes[sound] = load_takes(sound)
	return _takes[sound]


static func load_takes(sound: StringName) -> AudioStream:
	var set_of_takes := AudioStreamRandomizer.new()
	set_of_takes.playback_mode = AudioStreamRandomizer.PLAYBACK_RANDOM_NO_REPEATS
	set_of_takes.random_pitch = PITCH_DRIFT
	set_of_takes.random_volume_offset_db = LEVEL_DRIFT_DB
	for number in range(1, MOST_TAKES + 1):
		var path := FOLDER % [sound, number]
		if not ResourceLoader.exists(path):
			break
		set_of_takes.add_stream(-1, load(path) as AudioStream)
	return set_of_takes if set_of_takes.streams_count > 0 else null


## A silent voice while the rank has some left. Then the player's sounds and warnings take their
## own oldest one, and all others the farthest one, unless they are farther themselves; -1 is none.
func _find_voice(rank: Rank, point: Vector3) -> int:
	var silent := -1
	var lowest := -1
	var own: Array[int] = []
	for index in range(VOICES):
		if not _voices[index].playing:
			silent = index
		elif _ranks[index] == rank:
			own.append(index)
		elif _ranks[index] < rank and (lowest < 0 or _is_worth_less(index, lowest)):
			lowest = index
	if own.size() < RANK_VOICES[rank]:
		if silent >= 0:
			return silent
		if lowest >= 0:
			return lowest
	if own.is_empty():
		return -1
	if rank >= Rank.PLAYER:
		return own.reduce(func(one: int, other: int) -> int: return other if _began[other] < _began[one] else one)
	var ear := _ear(point)
	var farthest: int = own.reduce(func(one: int, other: int) -> int:
		return other if ear.distance_squared_to(_voices[other].global_position) > ear.distance_squared_to(_voices[one].global_position) else one)
	return farthest if ear.distance_squared_to(_voices[farthest].global_position) >= ear.distance_squared_to(point) else -1


func _is_worth_less(one: int, other: int) -> bool:
	return _ranks[one] < _ranks[other] or (_ranks[one] == _ranks[other] and _began[one] < _began[other])


func _ear(otherwise: Vector3) -> Vector3:
	var camera := get_viewport().get_camera_3d()
	return camera.global_position if camera != null else otherwise


## How many voices of a rank sound now.
func voices_of(rank: Rank) -> int:
	return range(VOICES).filter(func(index: int) -> bool: return _voices[index].playing and _ranks[index] == rank).size()
