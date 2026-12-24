class_name NightLamp
extends OmniLight3D
## A lamp or a fire: faint by day and bright at night, with a small flicker.

@export var day_energy: float = 0.35
@export var night_energy: float = 2.4

var _clock: DayClock
var _phase: float


func _ready() -> void:
	_clock = get_tree().root.find_child("DayClock", true, false) as DayClock
	_phase = fposmod(global_position.x * 0.37 + global_position.z * 0.71, TAU)


func _process(_delta: float) -> void:
	if _clock == null:
		return
	var time := Time.get_ticks_msec() * 0.001 + _phase
	light_energy = lerpf(day_energy, night_energy, darkness(_clock.hour)) * (1.0 + 0.07 * sin(time * 7.0) + 0.05 * sin(time * 12.7))


## 0 by day and 1 at night, with an hour of dusk and dawn between them.
static func darkness(hour: float) -> float:
	return 1.0 - smoothstep(5.2, 6.8, hour) * (1.0 - smoothstep(18.0, 19.6, hour))
