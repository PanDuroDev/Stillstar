class_name DayClock
extends Node
## The time of day and of the year. It only counts; SkyLight paints the sky from it, and
## BiomeWeather and the climate shaders follow its seasons.

enum Season { SPRING, SUMMER, AUTUMN, WINTER }

const GROUP := &"day_clock"
const SEASONS := 4.0
## Skipped time runs by this fast, in game hours and in seasons per second.
const SKIP_HOURS := 2.5
const SKIP_SEASONS := 0.4

## Real minutes that one game day lasts.
@export_range(0.5, 240.0) var minutes_per_day := 24.0
## Game days that one season lasts.
@export_range(1, 30) var days_per_season := 3
@export_range(0.0, 24.0) var hour := 9.0:
	set(value):
		hour = fposmod(value, 24.0)
## The place in the year: 0 is the first day of spring, 1 of summer, 2 of autumn, 3 of winter.
@export_range(0.0, 4.0) var year := 1.0:
	set(value):
		year = fposmod(value, SEASONS)

var is_running := true

var _hours_to_skip := 0.0
var _seasons_to_skip := 0.0


static func of(node: Node) -> DayClock:
	return node.get_tree().get_first_node_in_group(GROUP) as DayClock


func _enter_tree() -> void:
	add_to_group(GROUP)


func _process(delta: float) -> void:
	if is_running:
		advance(delta / (minutes_per_day * 60.0) * 24.0)
	if _hours_to_skip > 0.0:
		var step := minf(_hours_to_skip, delta * SKIP_HOURS)
		_hours_to_skip -= step
		advance(step)
	if _seasons_to_skip > 0.0:
		var step := minf(_seasons_to_skip, delta * SKIP_SEASONS)
		_seasons_to_skip -= step
		year += step


func advance(hours: float) -> void:
	hour += hours
	year += hours / 24.0 / days_per_season


## Lets some hours run by quickly.
func skip_hours(hours: float) -> void:
	_hours_to_skip += hours


## Runs quickly on to the middle of the next season.
func skip_season() -> void:
	var goal := year + _seasons_to_skip
	_seasons_to_skip += floorf(goal) + 1.5 - goal


func season() -> Season:
	return int(year) as Season


## 1 deep in the night and 0 by day, with a soft change at dusk and dawn.
func night() -> float:
	return maxf(smoothstep(18.7, 20.4, hour), 1.0 - smoothstep(4.8, 6.3, hour))


## Spring blossom, high summer, autumn colour, and winter, each from 0 to 1. All four are 0 as
## summer begins, which is how the world was painted.
func seasons() -> Vector4:
	return seasons_at(year)


static func seasons_at(at: float) -> Vector4:
	return Vector4(
		_rise_and_fall(at, 0.0, 0.3, 0.6, 0.95), _rise_and_fall(at, 1.05, 1.45, 1.75, 2.1),
		_rise_and_fall(at, 2.0, 2.4, 2.75, 3.05), _rise_and_fall(at, 2.9, 3.25, 3.7, 4.05)
	)


static func _rise_and_fall(at: float, from: float, full: float, wane: float, to: float) -> float:
	# A season may run over the turn of the year.
	if at < from - 1.0:
		at += SEASONS
	return smoothstep(from, full, at) * (1.0 - smoothstep(wane, to, at))


## Warmth that the season adds to the climate's own temperature.
func warmth() -> float:
	var now := seasons()
	return 0.05 * now.y - 0.05 * now.z - 0.3 * now.w - 0.02 * night()
