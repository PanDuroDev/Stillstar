class_name AreaSound
extends Node
## The air of each area, the answer of its land to loud sounds, and the dull hearing under
## water. The air makes way for blows and shots: the bus "Air" is ducked by the bus "World".

const FOLDER := "res://assets/audio/ambience/%s.wav"
## Kinds of area of AreaTracker and their loops. Every other area is a ruined city.
const LOOPS: Dictionary[String, StringName] = {
	"Meadow": &"meadow", "Snowfields": &"snow", "Desert": &"desert", "Coast": &"coast",
}
const CITY := &"city"
## The files are recorded this much louder than they play.
const LOOP_LEVEL := -18.0
const FADE_SECONDS := 4.0
## Gusts, breaking waves, and creaks sound from chance places around the listener, at chance
## times. Animals are not among them: Wildlife sounds each one from where it is.
const CALLS: Dictionary[StringName, StringName] = {
	&"meadow": &"call_meadow", &"snow": &"call_snow", &"desert": &"call_desert",
	&"coast": &"call_coast", &"city": &"call_city",
}
const CALL_VOICES := 4
const SHORTEST_WAIT := 2.0
const LONGEST_WAIT := 7.0
const NEAREST_CALL := 14.0
const FARTHEST_CALL := 45.0
const WORLD_BUS := &"World"
const AIR_BUS := &"Air"
## Two short echoes off the fronts of a street. In the open there is nothing to echo.
const STREET := 0
const MUFFLE_OF: Dictionary[StringName, int] = {&"World": 1, &"Air": 1}

@export var tracker_path: NodePath
@export var underwater_view_path: NodePath

var _airs: Dictionary[StringName, AudioStreamPlayer] = {}
var _shares: Dictionary[StringName, float] = {}
var _current: StringName = &""
var _calls: Array[AudioStreamPlayer3D] = []
var _until_call: float = 1.0

@onready var _tracker: AreaTracker = get_node(tracker_path) as AreaTracker
@onready var _underwater: UnderwaterView = get_node(underwater_view_path) as UnderwaterView


static func loop_for(area: String) -> StringName:
	return &"" if area.is_empty() else LOOPS.get(area, CITY)


func _ready() -> void:
	for loop: StringName in LOOPS.values() + [CITY]:
		_airs[loop] = _air(loop)
		_shares[loop] = 0.0
	for _index in range(CALL_VOICES):
		var voice := AudioStreamPlayer3D.new()
		voice.bus = AIR_BUS
		voice.unit_size = SoundBank.FULL_DISTANCE
		voice.max_db = 0.0
		add_child(voice)
		_calls.append(voice)


func _exit_tree() -> void:
	_enable(WORLD_BUS, STREET, false)
	_muffle(false)


func _process(delta: float) -> void:
	_current = loop_for(_tracker.kind)
	for loop in _airs:
		var air := _airs[loop]
		var share := move_toward(_shares[loop], 1.0 if loop == _current else 0.0, delta / FADE_SECONDS)
		_shares[loop] = share
		# Equal power: two airs that trade places leave no dip between them.
		air.volume_db = LOOP_LEVEL + linear_to_db(maxf(sin(share * PI * 0.5), 0.001))
		if share > 0.0 and not air.playing:
			air.play(randf() * air.stream.get_length())
		elif share <= 0.0 and air.playing:
			air.stop()
	var is_submerged := _underwater.is_submerged()
	var is_street := _current == CITY and not is_submerged
	_enable(WORLD_BUS, STREET, is_street)
	_muffle(is_submerged)
	var sounds := CombatEffects.of(self).sounds()
	_until_call -= delta
	if _until_call <= 0.0:
		_until_call = randf_range(SHORTEST_WAIT, LONGEST_WAIT)
		if not is_submerged:
			_call()
	sounds.returns = &"" if is_submerged else &"tail_city" if is_street else &"tail_open"


## The land makes itself heard somewhere nearby.
func _call() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or not CALLS.has(_current):
		return
	for voice in _calls:
		if voice.playing:
			continue
		var aside := Vector2.from_angle(randf() * TAU) * randf_range(NEAREST_CALL, FARTHEST_CALL)
		voice.global_position = camera.global_position + Vector3(aside.x, randf_range(0.0, 8.0), aside.y)
		voice.stream = CombatEffects.of(self).sounds().takes_of(CALLS[_current])
		voice.play()
		return


func current_loop() -> StringName:
	return _current


func _muffle(is_on: bool) -> void:
	for bus_name in MUFFLE_OF:
		_enable(bus_name, MUFFLE_OF[bus_name], is_on)


func _enable(bus_name: StringName, effect: int, is_on: bool) -> void:
	var bus := AudioServer.get_bus_index(bus_name)
	if AudioServer.is_bus_effect_enabled(bus, effect) != is_on:
		AudioServer.set_bus_effect_enabled(bus, effect, is_on)


static func load_loop(loop: StringName) -> AudioStreamWAV:
	var sound := load(FOLDER % loop) as AudioStreamWAV
	sound.loop_mode = AudioStreamWAV.LOOP_FORWARD
	sound.loop_end = roundi(sound.get_length() * sound.mix_rate)
	return sound


func _air(loop: StringName) -> AudioStreamPlayer:
	var air := AudioStreamPlayer.new()
	air.name = String(loop).to_pascal_case()
	air.stream = load_loop(loop)
	air.bus = AIR_BUS
	add_child(air)
	return air
