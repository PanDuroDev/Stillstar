class_name BiomeWeather
extends Node3D
## The weather of the world. Each climate lives through its own spells, minutes long, and the
## sky over a place is a blend of those around it, by ClimateField. Whether it rains or snows
## follows from the temperature. The ground keeps the rain and the snow for a while.

## A spell: cloud cover, how grey the sky is, how much falls, wind, blown dust, and shimmering heat.
const KINDS: Dictionary[StringName, Array] = {
	&"clear": [0.34, 0.0, 0.0, 0.0, 0.0, 0.0],
	&"cloudy": [0.56, 0.3, 0.0, 0.15, 0.0, 0.0],
	&"rain": [0.62, 0.8, 0.45, 0.3, 0.0, 0.0],
	&"heavy_rain": [0.76, 1.0, 1.0, 0.7, 0.0, 0.0],
	&"snowfall": [0.5, 0.35, 0.4, 0.15, 0.0, 0.0],
	&"blizzard": [0.8, 0.95, 1.0, 1.0, 0.0, 0.0],
	&"heat_haze": [0.22, 0.0, 0.0, 0.0, 0.0, 1.0],
	&"dust": [0.3, 0.1, 0.0, 0.6, 1.0, 0.0],
	&"sea_wind": [0.48, 0.1, 0.0, 0.65, 0.0, 0.0],
}
enum { CLOUD, GREY, FALL, WIND, DUST, HEAT }

## The spells that each climate knows, in the order of ClimateField.Climate, and how common each is.
const SPELLS: Array[Dictionary] = [
	{&"clear": 5.0, &"cloudy": 3.0, &"rain": 2.0, &"heavy_rain": 1.0},
	{&"snowfall": 4.0, &"clear": 3.0, &"cloudy": 2.0, &"blizzard": 1.2},
	{&"clear": 4.0, &"heat_haze": 3.0, &"dust": 2.5, &"rain": 0.25},
	{&"clear": 4.0, &"sea_wind": 3.0, &"rain": 2.0, &"heavy_rain": 0.7},
]
## The world opens on a clear morning.
const OPENING: Array[StringName] = [&"clear", &"snowfall", &"clear", &"clear"]
## The temperature that each climate's ground keeps, before the season's warmth.
const GROUND_WARMTH: Array[float] = [0.5, 0.1, 0.92, 0.46]
const SHORTEST_SPELL := 150.0
const LONGEST_SPELL := 330.0
const OPENING_SPELL := 300.0
## Seconds in which one spell turns into the next; a developer's key hurries it.
const TURN_SECONDS := 28.0
const HURRIED_SECONDS := 4.0
## How the sky follows a camera that crosses a border, in climate shares per second.
const TRAVEL_SPEED := 0.5
## Seconds of the heaviest rain that soak the ground, and of dry air that dry it.
const SOAK_SECONDS := 30.0
const DRY_SECONDS := 100.0
const SETTLE_SECONDS := 60.0
const MELT_SECONDS := 80.0
## A little sand always drifts over the desert.
const DRIFTING_SAND := 0.3
const NEAREST_BOLT := 9.0
const FARTHEST_BOLT := 26.0

@export var clock_path: NodePath
@export var underwater_view_path: NodePath

## What rules the place of the camera, in the order of ClimateField.Climate.
var share := Vector4(1, 0, 0, 0)
## At the camera, from 0 to 1.
var rain := 0.0
var snowfall := 0.0
var wind := 0.0

var _spells: Array[StringName] = OPENING.duplicate()
var _spell_left: Array[float] = []
## What each climate's sky does now, on its way to its spell.
var _skies: Array[PackedFloat32Array] = []
var _wet := Vector4.ZERO
var _fresh_snow := Vector4.ZERO
var _turn_seconds := TURN_SECONDS
var _here := PackedFloat32Array(KINDS[&"clear"])
var _until_bolt := NEAREST_BOLT
var _is_placed := false
var _chance := RandomNumberGenerator.new()

@onready var _clock: DayClock = get_node(clock_path) as DayClock
@onready var _underwater: UnderwaterView = get_node(underwater_view_path) as UnderwaterView
@onready var _rainfall: Rainfall = $Rainfall
@onready var _dust: GPUParticles3D = $Dust
@onready var _heat: MeshInstance3D = $HeatHaze
## The lightning, its light, and its thunder.
@onready var bolt: StormBolt = $StormBolt


func _ready() -> void:
	_chance.randomize()
	for climate in range(SPELLS.size()):
		_skies.append(PackedFloat32Array(KINDS[_spells[climate]]))
		_spell_left.append(OPENING_SPELL + _chance.randf_range(0.0, 60.0))
	_apply()


func _exit_tree() -> void:
	for parameter: StringName in [&"climate_wet", &"climate_fresh_snow", &"season_share", &"weather_now"]:
		RenderingServer.global_shader_parameter_set(parameter, Vector4.ZERO)


func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	global_position = camera.global_position
	if not get_tree().paused:
		for climate in range(SPELLS.size()):
			_spell_left[climate] -= delta
			if _spell_left[climate] <= 0.0:
				begin(climate, _next_spell(climate))
				_turn_seconds = TURN_SECONDS
	_travel(delta)
	_turn(delta / _turn_seconds)
	_weather_ground(delta)
	_strike(delta)
	_apply()


## The chance of each spell in a climate at a time of the year.
static func odds(climate: int, seasons: Vector4) -> Dictionary:
	var chances := SPELLS[climate].duplicate()
	for spell: StringName in [&"rain", &"heavy_rain", &"cloudy"]:
		if chances.has(spell):
			chances[spell] *= 1.0 + 0.7 * seasons.z - 0.35 * seasons.y
	if chances.has(&"heat_haze"):
		chances[&"heat_haze"] *= 1.0 + seasons.y - 0.9 * seasons.w
	if chances.has(&"blizzard"):
		chances[&"blizzard"] *= 1.0 + seasons.w - 0.7 * seasons.y
	return chances


func _next_spell(climate: int) -> StringName:
	var chances := odds(climate, _clock.seasons())
	chances.erase(_spells[climate])
	# Heavy rain builds up from rain, and a blizzard from snowfall.
	for pair: Array in [[&"heavy_rain", &"rain"], [&"blizzard", &"snowfall"]]:
		if _spells[climate] != pair[1]:
			chances.erase(pair[0])
	var total := 0.0
	for spell: StringName in chances:
		total += chances[spell]
	var pick := _chance.randf() * total
	for spell: StringName in chances:
		pick -= chances[spell]
		if pick <= 0.0:
			return spell
	return chances.keys()[0]


func begin(climate: int, spell: StringName) -> void:
	assert(SPELLS[climate].has(spell), "This climate does not know the spell.")
	_spells[climate] = spell
	_spell_left[climate] = _chance.randf_range(SHORTEST_SPELL, LONGEST_SPELL)


func spell_of(climate: int) -> StringName:
	return _spells[climate]


## The spell of the climate that rules the camera's place.
func spell_here() -> StringName:
	return _spells[ClimateField.strongest(share)]


## Goes on to the next spell that this place knows, without the wait.
func hurry_on() -> void:
	var climate := ClimateField.strongest(share)
	var known := SPELLS[climate].keys()
	begin(climate, known[(known.find(_spells[climate]) + 1) % known.size()])
	_turn_seconds = HURRIED_SECONDS


## Puts everything at rest at once: a spell wherever it is known, a sky that has turned, and
## ground as wet or white as the spell leaves it. For tests and pictures.
func settle(spell: StringName = &"") -> void:
	bolt.still(true)
	_is_placed = false
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		global_position = camera.global_position
	for climate in range(SPELLS.size()):
		if not spell.is_empty():
			begin(climate, spell if SPELLS[climate].has(spell) else OPENING[climate])
		_skies[climate] = PackedFloat32Array(KINDS[_spells[climate]])
		var falls := _skies[climate][FALL]
		var frozen := _frozen(GROUND_WARMTH[climate] + _clock.warmth())
		_wet[climate] = minf(falls * (1.0 - frozen) * 2.0, 1.0)
		_fresh_snow[climate] = minf(falls * frozen * 1.6, 1.0) if climate != ClimateField.Climate.SNOW else 0.0
	_travel(0.0)
	_apply()


## A camera that jumps far has the sky of its new place at once; one that walks sees it change.
func _travel(delta: float) -> void:
	var goal := ClimateField.shares(ClimateField.sample(global_position))
	var way := goal - share
	share += way * (minf(delta * TRAVEL_SPEED / maxf(way.length(), 0.0001), 1.0) if _is_placed else 1.0)
	_is_placed = true
	for part in range(_here.size()):
		_here[part] = 0.0
		for climate in range(SPELLS.size()):
			_here[part] += _skies[climate][part] * share[climate]
	var frozen := _frozen(ClimateField.temperature(global_position, _clock.warmth()))
	rain = _here[FALL] * (1.0 - frozen)
	snowfall = _here[FALL] * frozen
	wind = _here[WIND]


func _turn(step: float) -> void:
	for climate in range(SPELLS.size()):
		var goal := KINDS[_spells[climate]]
		for part in range(goal.size()):
			_skies[climate][part] = move_toward(_skies[climate][part], goal[part], step)


static func _frozen(temperature: float) -> float:
	return 1.0 - smoothstep(ClimateField.FREEZING - 0.03, ClimateField.FREEZING + 0.05, temperature)


func _weather_ground(delta: float) -> void:
	for climate in range(SPELLS.size()):
		var warmth := GROUND_WARMTH[climate] + _clock.warmth()
		var frozen := _frozen(warmth)
		var falls := _skies[climate][FALL]
		var wetting := falls * (1.0 - frozen)
		if wetting > 0.02:
			_wet[climate] = move_toward(_wet[climate], minf(wetting * 2.0, 1.0), delta / SOAK_SECONDS)
		else:
			_wet[climate] = move_toward(_wet[climate], 0.0, delta / DRY_SECONDS * (1.0 + warmth))
		# The snowfields are white by themselves.
		var settling := falls * frozen if climate != ClimateField.Climate.SNOW else 0.0
		if settling > 0.02:
			_fresh_snow[climate] = move_toward(_fresh_snow[climate], minf(settling * 1.6, 1.0), delta / SETTLE_SECONDS)
		else:
			_fresh_snow[climate] = move_toward(_fresh_snow[climate], 0.0, delta / MELT_SECONDS * (1.3 - frozen))


## Heavy rain brings lightning from time to time. Nothing new strikes while the game rests.
func _strike(delta: float) -> void:
	bolt.advance(delta, global_position, _underwater.is_submerged())
	if rain < 0.7 or get_tree().paused:
		return
	_until_bolt -= delta
	if _until_bolt <= 0.0:
		_until_bolt = _chance.randf_range(NEAREST_BOLT, FARTHEST_BOLT)
		var ahead := -get_viewport().get_camera_3d().global_basis.z
		bolt.begin(StormStrike.choose(_chance, global_position, ahead, _ground_at, _closed_places()))


## The land or the water at a point, or -INF beyond the world.
func _ground_at(point: Vector3) -> float:
	var terrain := GroundKind.find_terrain(get_tree())
	var data := terrain.get("data") as Object if terrain != null else null
	var height: float = data.call("get_surface_height", point) if data != null else NAN
	return maxf(height, WaterSurface.highest_level_at(get_tree(), point)) if is_finite(height) else -INF


## Lightning never comes down on a place of the map, floating lands included, or on anybody.
func _closed_places() -> Array[Vector3]:
	var closed: Array[Vector3] = []
	for place: Dictionary in WorldPlaces.read().places:
		var point: Vector3 = place["point"]
		closed.append(Vector3(point.x, point.z, maxf(place.get("reach", 0.0), place.get("radius", 0.0)) + StormStrike.PLACE_GAP))
	for group: StringName in [&"player", PlayerCombat.TARGET_GROUP, DialogueSpot.GROUP]:
		for somebody: Node in get_tree().get_nodes_in_group(group):
			var body := somebody as Node3D if somebody is Node3D else somebody.get_parent() as Node3D
			if body != null and body.is_inside_tree():
				closed.append(Vector3(body.global_position.x, body.global_position.z, StormStrike.PERSON_GAP))
	return closed


func cloud() -> float:
	return _here[CLOUD]


func overcast() -> float:
	return _here[GREY]


## Sand in the air. Rain washes it out.
func dust() -> float:
	return _here[DUST] * (1.0 - minf(_here[FALL] * 3.0, 1.0))


func heat() -> float:
	return _here[HEAT] * (1.0 - _clock.night())


## How many times thicker than on a clear day the haze is.
func thickness() -> float:
	return 1.0 + 1.6 * rain + 11.0 * snowfall * snowfall + 5.0 * _here[DUST] + 0.4 * _here[HEAT]


## How far the haze closes over the sky itself.
func whiteout() -> float:
	return clampf(snowfall * 1.3 - 0.45, 0.0, 0.85) + 0.35 * _here[DUST]


## How wet the open ground here is.
func wetness() -> float:
	return clampf(_wet.dot(share), 0.0, 1.0)


func _apply() -> void:
	var is_dry := not _underwater.is_submerged()
	_rainfall.fall(rain if is_dry else 0.0, snowfall if is_dry else 0.0, wind)
	var sand := share.z * maxf(DRIFTING_SAND, _here[DUST]) * (1.0 - minf(_here[FALL] * 3.0, 1.0))
	_dust.emitting = sand > 0.02 and is_dry
	_dust.amount_ratio = maxf(sand, 0.02)
	_heat.visible = heat() > 0.02 and is_dry
	if _heat.visible:
		(_heat.material_override as ShaderMaterial).set_shader_parameter(&"strength", heat())
	RenderingServer.global_shader_parameter_set(&"climate_wet", _wet)
	RenderingServer.global_shader_parameter_set(&"climate_fresh_snow", _fresh_snow)
	RenderingServer.global_shader_parameter_set(&"season_share", _clock.seasons())
	RenderingServer.global_shader_parameter_set(&"weather_now", Vector4(rain, snowfall, wind, _clock.night()))
