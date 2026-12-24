class_name WeatherSound
extends Node
## Rain on open ground and on water, the howl of a blizzard, and thunder from far off. They
## play on the bus "Air", which dulls everything while the camera is under water.

const BUS := &"Air"
const RAIN_LIGHT := &"rain_light"
const RAIN_HEAVY := &"rain_heavy"
const RAIN_WATER := &"rain_water"
const BLIZZARD := &"blizzard"
const THUNDER := &"thunder"
const LOOPS: Array[StringName] = [RAIN_LIGHT, RAIN_HEAVY, RAIN_WATER, BLIZZARD]
const FADE_PER_SECOND := 0.8
const SAMPLE_INTERVAL := 0.5

var _voices: Dictionary[StringName, AudioStreamPlayer] = {}
var _levels: Dictionary[StringName, float] = {}
var _thunder := AudioStreamPlayer.new()
var _over_water := 0.0
var _until_sample := 0.0

@onready var _weather: BiomeWeather = get_parent() as BiomeWeather
@onready var _rainfall: Rainfall = $"../Rainfall"


func _ready() -> void:
	for loop in LOOPS:
		var voice := AudioStreamPlayer.new()
		voice.name = String(loop).to_pascal_case()
		voice.stream = AreaSound.load_loop(loop)
		voice.bus = BUS
		add_child(voice)
		_voices[loop] = voice
		_levels[loop] = 0.0
	_thunder.name = "Thunder"
	_thunder.bus = BUS
	add_child(_thunder)
	_weather.lightning.connect(_on_lightning)


## How loud each loop should be, from 0 to 1, for the weather at the ear.
static func wanted(rain: float, snowfall: float, wind: float, over_water: float) -> Dictionary[StringName, float]:
	var heavy := smoothstep(0.45, 0.95, rain)
	return {
		RAIN_LIGHT: smoothstep(0.0, 0.35, rain) * sqrt(1.0 - heavy) * (1.0 - 0.6 * over_water),
		RAIN_HEAVY: sqrt(heavy) * (1.0 - 0.4 * over_water),
		RAIN_WATER: smoothstep(0.0, 0.4, rain) * sqrt(over_water),
		BLIZZARD: smoothstep(0.35, 1.0, snowfall) * smoothstep(0.2, 0.9, wind),
	}


func _process(delta: float) -> void:
	_until_sample -= delta
	if _until_sample <= 0.0:
		_until_sample = SAMPLE_INTERVAL
		_over_water = _rainfall.water_share() if _weather.rain > 0.0 else 0.0
	var goals := wanted(_weather.rain, _weather.snowfall, _weather.wind, _over_water)
	for loop in LOOPS:
		var voice := _voices[loop]
		var level := move_toward(_levels[loop], goals[loop], delta * FADE_PER_SECOND)
		_levels[loop] = level
		voice.volume_db = AreaSound.LOOP_LEVEL + linear_to_db(maxf(level, 0.001))
		if level > 0.0 and not voice.playing:
			voice.play(randf() * voice.stream.get_length())
		elif level <= 0.0 and voice.playing:
			voice.stop()


func level_of(loop: StringName) -> float:
	return _levels[loop]


func _on_lightning(delay: float) -> void:
	await get_tree().create_timer(delay, false).timeout
	if not is_inside_tree():
		return
	_thunder.stream = CombatEffects.of(self).sounds().takes_of(THUNDER)
	# The longer the wait, the farther the bolt.
	_thunder.volume_db = -1.5 * delay
	_thunder.play()
