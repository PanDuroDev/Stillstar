class_name AreaSound
extends Node
## The air of each area, its echo, and the dull hearing under water. The air makes way for
## blows and shots: the bus "Air" is ducked by the bus "World".

const FOLDER := "res://assets/audio/ambience/%s.wav"
## Area names of AreaTracker and their loops. Every other area is a ruined city.
const LOOPS: Dictionary[String, StringName] = {
	"Meadow": &"meadow", "Snowfields": &"snow", "Desert": &"desert", "Coast": &"coast",
}
const CITY := &"city"
## The files are recorded this much louder than they play.
const LOOP_LEVEL := -18.0
const SILENCE := -60.0
const FADE_DB_PER_SECOND := 14.0
## Share of echo in the open and between buildings.
const OPEN_ECHO := 0.02
const CITY_ECHO := 0.16
const WORLD_BUS := &"World"
const AIR_BUS := &"Air"
const ECHO := 0
const MUFFLE := 1

@export var tracker_path: NodePath
@export var underwater_view_path: NodePath

var _airs: Dictionary[StringName, AudioStreamPlayer] = {}
var _current: StringName = &""
var _echo: AudioEffectReverb

@onready var _tracker: AreaTracker = get_node(tracker_path) as AreaTracker
@onready var _underwater: UnderwaterView = get_node(underwater_view_path) as UnderwaterView


static func loop_for(area: String) -> StringName:
	return &"" if area.is_empty() else LOOPS.get(area, CITY)


func _ready() -> void:
	_echo = AudioServer.get_bus_effect(AudioServer.get_bus_index(WORLD_BUS), ECHO) as AudioEffectReverb
	_echo.wet = OPEN_ECHO
	for loop: StringName in LOOPS.values() + [CITY]:
		_airs[loop] = _air(loop)


func _exit_tree() -> void:
	_muffle(false)


func _process(delta: float) -> void:
	_current = loop_for(_tracker.area)
	for loop in _airs:
		var air := _airs[loop]
		var goal := LOOP_LEVEL if loop == _current else SILENCE
		air.volume_db = move_toward(air.volume_db, goal, FADE_DB_PER_SECOND * delta)
		if air.volume_db > SILENCE and not air.playing:
			air.play()
		elif air.volume_db <= SILENCE and air.playing:
			air.stop()
	_echo.wet = move_toward(_echo.wet, CITY_ECHO if _current == CITY else OPEN_ECHO, delta * 0.08)
	_muffle(_underwater.is_submerged())


func current_loop() -> StringName:
	return _current


func _muffle(is_on: bool) -> void:
	for bus_name: StringName in [WORLD_BUS, AIR_BUS]:
		var bus := AudioServer.get_bus_index(bus_name)
		if AudioServer.is_bus_effect_enabled(bus, MUFFLE) != is_on:
			AudioServer.set_bus_effect_enabled(bus, MUFFLE, is_on)


func _air(loop: StringName) -> AudioStreamPlayer:
	var sound := load(FOLDER % loop) as AudioStreamWAV
	sound.loop_mode = AudioStreamWAV.LOOP_FORWARD
	sound.loop_end = roundi(sound.get_length() * sound.mix_rate)
	var air := AudioStreamPlayer.new()
	air.name = String(loop).to_pascal_case()
	air.stream = sound
	air.bus = AIR_BUS
	air.volume_db = SILENCE
	add_child(air)
	return air
