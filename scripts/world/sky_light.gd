class_name SkyLight
extends Node
## Paints the hour: sun and moon, light, sky, haze, and the light on everything unlit. The
## weather greys it, but no hour or storm turns the world black or colourless.

## Morning light stays where the world was painted for it: at nine the sun stands at the
## height and bearing of the authored one. It climbs over the western forest and sets over the desert.
const SUNRISE := 5.5
const SUNSET := 19.4
const NOON_HEIGHT := 67.5
const MORNING_BEARING := -32.0
const DEGREES_PER_HOUR := 12.0
## The sun and the moon share one light, and trade places while it is out.
const MOON_FROM := 19.6
const MOON_TO := 5.3
## Light never falls flatter than this, or shadows would stretch without end.
const LOWEST_SUN := 12.0
const MOON_HEIGHT := 27.0
## The light turns in small steps. A shadow map that turns every frame lets edges crawl.
const LIGHT_STEP := 0.35

const OVERCAST_TOP := Color(0.42, 0.57, 0.74)
const OVERCAST_LOW := Color(0.68, 0.82, 0.9)
const OVERCAST_CLOUD := Color(0.84, 0.92, 0.98)
const OVERCAST_SHADE := Color(0.46, 0.58, 0.73)

@export var clock_path: NodePath
@export var weather_path: NodePath
@export var sun_path: NodePath
@export var world_environment_path: NodePath
@export var snow_haze := Color(0.82, 0.9, 0.98)
@export var desert_haze := Color(0.86, 0.87, 0.84)

var _clear_fog_density: float
var _light_direction := Vector3.ZERO
var _storm_color := EffectPalette.tone(&"storm").core.lerp(EffectPalette.tone(&"storm").base, 0.5)

@onready var _clock: DayClock = get_node(clock_path) as DayClock
@onready var _weather: BiomeWeather = get_node(weather_path) as BiomeWeather
@onready var _storm: StormBolt = _weather.get_node(^"StormBolt") as StormBolt
@onready var _sun: DirectionalLight3D = get_node(sun_path) as DirectionalLight3D
@onready var _environment: Environment = (get_node(world_environment_path) as WorldEnvironment).environment
@onready var _sky: ShaderMaterial = _environment.sky.sky_material as ShaderMaterial


func _ready() -> void:
	# The painted morning is the measure of what the scene file sets.
	process_priority = 10
	_clear_fog_density = _environment.fog_density
	_paint()


func _exit_tree() -> void:
	RenderingServer.global_shader_parameter_set(&"sky_tint", Vector4.ONE)


func _process(_delta: float) -> void:
	_paint()


## A flash that stood still in a paused sky would only blind.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED and is_node_ready():
		_storm.still()
		_paint()


## Unit vector towards the sun; below the horizon at night.
static func sun_direction(hour: float) -> Vector3:
	var height := NOON_HEIGHT * sin(PI * (hour - SUNRISE) / (SUNSET - SUNRISE))
	return _towards(height, MORNING_BEARING + (hour - 9.0) * DEGREES_PER_HOUR)


## The moon passes low over the northern mountains.
static func moon_direction(hour: float) -> Vector3:
	var share := fposmod(hour - MOON_FROM, 24.0) / fposmod(MOON_TO - MOON_FROM, 24.0)
	return _towards(MOON_HEIGHT + 14.0 * sin(PI * minf(share, 1.0)), lerpf(135.0, 215.0, minf(share, 1.0)))


static func is_moon_up(hour: float) -> bool:
	return hour > MOON_FROM or hour < MOON_TO


## The direction towards the one light of the world.
static func light_direction(hour: float) -> Vector3:
	if is_moon_up(hour):
		return moon_direction(hour)
	var sun := sun_direction(hour)
	var lowest := sin(deg_to_rad(LOWEST_SUN))
	if sun.y >= lowest:
		return sun
	var level := Vector2(sun.x, sun.z).normalized() * cos(deg_to_rad(LOWEST_SUN))
	return Vector3(level.x, lowest, level.y)


static func _towards(height: float, bearing: float) -> Vector3:
	return Basis.from_euler(Vector3(deg_to_rad(-height), deg_to_rad(bearing), 0.0)).z


func _paint() -> void:
	var hour := _clock.hour
	var now := DayPalette.at(hour)
	var grey := _weather.overcast()
	var gloom := lerpf(1.0, 0.86, grey)
	var tint := now.tint * gloom
	var towards := light_direction(hour)
	if _light_direction.angle_to(towards) > deg_to_rad(LIGHT_STEP) or _light_direction == Vector3.ZERO:
		_light_direction = towards
		_sun.global_basis = Basis.looking_at(-towards)
	_sun.light_color = now.light.lerp(Color(0.8, 0.9, 1.0) * now.light.lerp(Color.WHITE, 0.6), grey * 0.8)
	_sun.light_energy = now.light_energy * lerpf(1.0, 0.62, grey)

	var horizon := now.horizon.lerp(OVERCAST_LOW * now.tint, grey * 0.9)
	var paints := {
		&"zenith_color": now.zenith.lerp(OVERCAST_TOP * now.tint, grey * 0.9), &"horizon_color": horizon,
		&"ground_color": now.ground.lerp(OVERCAST_LOW * tint, grey * 0.7),
		&"cloud_lit_color": now.cloud_lit.lerp(OVERCAST_CLOUD * now.tint, grey),
		&"cloud_shadow_color": now.cloud_shade.lerp(OVERCAST_SHADE * now.tint, grey),
		&"glow_color": Color(now.glow, now.glow.a * (1.0 - grey * 0.85)),
		&"sun_direction": sun_direction(hour), &"moon_direction": moon_direction(hour), &"stars": now.stars,
		&"cloud_light": smoothstep(0.0, 0.35, now.light_energy), &"cloud_coverage": _weather.cloud() * lerpf(1.0, 0.86, now.stars * (1.0 - grey)),
		&"veil": smoothstep(0.35, 0.95, grey), &"flash": _storm.glow,
		&"flash_direction": _storm.direction, &"flash_spread": _storm.spread, &"flash_color": _storm_color,
	}
	for paint: StringName in paints:
		_sky.set_shader_parameter(paint, paints[paint])

	var share := _weather.share
	var haze := now.fog.lerp(OVERCAST_LOW * tint, grey * 0.75)
	haze = haze.lerp(snow_haze * tint, share.y).lerp(desert_haze * now.fog.lerp(Color.WHITE, 0.5) * tint, share.z)
	haze = haze.lerp(Color(0.93, 0.78, 0.55) * tint, _weather.dust() * 0.8)
	_environment.fog_light_color = haze
	_environment.fog_density = _clear_fog_density * _weather.thickness()
	_environment.fog_sky_affect = _weather.whiteout()
	_environment.ambient_light_color = now.fill
	_environment.ambient_light_sky_contribution = now.sky_fill
	_environment.ambient_light_energy = now.ambient * lerpf(1.0, 1.15, grey) + _storm.flash * 0.3
	_environment.adjustment_saturation = now.saturation

	var unlit := tint.srgb_to_linear()
	RenderingServer.global_shader_parameter_set(&"sky_tint", Vector4(unlit.r, unlit.g, unlit.b, 1.0))
	var mirror := horizon.srgb_to_linear()
	RenderingServer.global_shader_parameter_set(&"sky_mirror", Vector4(mirror.r, mirror.g, mirror.b, 1.0))
