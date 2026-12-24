class_name TitleView
extends Camera3D
## The picture behind the title: a slow look at the character, in front of the living world.

const DISTANCE := 3.1
const HEIGHT := 1.25
const LOOK_HEIGHT := 1.12
## The camera stands left of the character, which leaves the left of the screen to the menu.
const SIDE := 0.95
const TURN := 24.0
const SWAY := 5.0
const SWAY_PACE := 0.22

var _player: PlayerController
var _clock: float = 0.0


func _init() -> void:
	fov = 42.0
	h_offset = -SIDE


func show_player(player: PlayerController) -> void:
	_player = player
	_clock = 0.0
	_place()
	make_current()


func _process(delta: float) -> void:
	if current and _player != null:
		_clock += delta
		_place()


func _place() -> void:
	var angle := deg_to_rad(TURN + sin(_clock * SWAY_PACE) * SWAY)
	var foot := _player.global_position
	var out := _player.facing_direction().rotated(Vector3.UP, angle)
	var place := foot + out * DISTANCE + Vector3.UP * HEIGHT
	place.y = maxf(place.y, _player.ground_height_at(place) + 0.5)
	look_at_from_position(place, foot + Vector3.UP * LOOK_HEIGHT)
