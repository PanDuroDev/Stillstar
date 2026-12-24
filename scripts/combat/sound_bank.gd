class_name SoundBank
extends Node3D
## Plays the short sounds of the world. A sound is a set of takes, <name>_1.wav, <name>_2.wav
## and on, and the same take never plays twice in a row.

const FOLDER := "res://assets/audio/combat/%s_%d.wav"
const BUS := &"World"
const VOICES := 24
const MOST_TAKES := 8
## Pitch and level drift this far from the file, so that repeats sound alive.
const PITCH_DRIFT := 1.045
const LEVEL_DRIFT_DB := 1.2
## The same sound from several targets of one blow is heard once.
const ECHO_MSEC := 35
## Full level within about the camera's own distance, then half for each doubling.
const FULL_DISTANCE := 7.0
const HEARING_DISTANCE := 110.0

## Loud sounds come back from the land around them: the level of their return, in dB.
const RETURNS: Dictionary[StringName, float] = {
	&"slam": 2.0, &"break": 0.0, &"pistol_shot": 0.0, &"rifle_shot": -4.0, &"sniper_shot": 3.0, &"hit_heavy": -7.0,
	&"stone_break": -5.0, &"tree_fall": -3.0, &"tree_crack": -7.0, &"parry": -7.0, &"ultimate": -3.0,
}
## Automatic fire renews its return only this often.
const RETURN_MSEC := 180

## Where the returns come from: tail_open or tail_city. Empty under water.
var returns: StringName = &"tail_open"

## Files on their way from the disk, and those that arrived and are kept.
var _coming: PackedStringArray = []
var _kept: Array[Resource] = []
var _takes: Dictionary[StringName, AudioStream] = {}
var _last_played: Dictionary[StringName, int] = {}
var _voices: Array[AudioStreamPlayer3D] = []
var _next: int = 0
var _return_voices: Array[AudioStreamPlayer] = []
var _next_return: int = 0
var _last_return: int = -RETURN_MSEC


func _ready() -> void:
	_fetch_all()
	for _index in range(VOICES):
		var voice := AudioStreamPlayer3D.new()
		voice.bus = BUS
		voice.unit_size = FULL_DISTANCE
		# The default lets close sounds rise 3 dB above their mix.
		voice.max_db = 0.0
		voice.max_distance = HEARING_DISTANCE
		voice.panning_strength = 0.7
		add_child(voice)
		_voices.append(voice)
	for _index in range(4):
		# From all around the listener, so not from a point.
		var voice := AudioStreamPlayer.new()
		voice.bus = BUS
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
	set_process(not _coming.is_empty())


func play(sound: StringName, point: Vector3, volume_db: float = 0.0) -> AudioStreamPlayer3D:
	var stream := takes_of(sound)
	var now := Time.get_ticks_msec()
	if stream == null or now - _last_played.get(sound, -ECHO_MSEC) < ECHO_MSEC:
		return null
	_last_played[sound] = now
	var voice := _free_voice()
	voice.stream = stream
	voice.global_position = point
	voice.volume_db = volume_db
	# A louder call may reach past the ceiling of its file's level.
	voice.max_db = maxf(volume_db, 0.0)
	voice.play()
	if RETURNS.has(sound):
		_answer(point, volume_db + RETURNS[sound], now)
	return voice


## The land answers a loud sound. A far sound is quieter, but so is its return.
func _answer(point: Vector3, volume_db: float, now: int) -> void:
	if returns.is_empty() or now - _last_return < RETURN_MSEC:
		return
	_last_return = now
	var camera := get_viewport().get_camera_3d()
	var distance := camera.global_position.distance_to(point) if camera != null else 0.0
	var voice := _return_voices[_next_return]
	_next_return = (_next_return + 1) % _return_voices.size()
	voice.stream = takes_of(returns)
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


## A silent voice, or else the one that began longest ago.
func _free_voice() -> AudioStreamPlayer3D:
	for offset in range(VOICES):
		var index := (_next + offset) % VOICES
		if not _voices[index].playing:
			_next = (index + 1) % VOICES
			return _voices[index]
	var oldest := _voices[_next]
	_next = (_next + 1) % VOICES
	return oldest
