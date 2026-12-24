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

var _takes: Dictionary[StringName, AudioStream] = {}
var _last_played: Dictionary[StringName, int] = {}
var _voices: Array[AudioStreamPlayer3D] = []
var _next: int = 0


func _ready() -> void:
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
	return voice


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
