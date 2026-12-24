class_name MenuView
extends Camera3D
## The picture beside an open menu: the character from the knees up, sharp and well lit, in the room that the
## page leaves free, with the land behind her out of focus. Where there is no room for a
## portrait, such as in deep water, it keeps the place of the game's own camera.

const DISTANCE := 2.05
const HEIGHT := 1.32
const LOOK_HEIGHT := 1.17
const CHEST := 1.2
const EYE_HEIGHT := 1.42
const LENS := 42.0
const SWAY := 5.0
const SWAY_PACE := 0.22
## The lens closes in on her while the page arrives.
const PUSH := 7.0
const PUSH_TIME := 0.4
## Places to look from, as degrees from her face; the first free one is taken.
const TURNS: Array[float] = [24.0, -24.0, 50.0, -50.0, 80.0, -80.0]
const BLUR := 0.07
const CATCH_UP := 9.0
## An entry of the page hangs this far before the lens, between the camera and her.
const PAGE_DEPTH := 1.05
## The entries lie close together, so her nod between them is made larger to be seen.
const NOD := 1.7

## Where she stands across the screen: -1 is the left edge and 1 the right.
var aim: float = 0.4
## 1 for a soft land behind her, 0 for a clear one.
var softness: float = 1.0
var is_portrait: bool = false
## The place on the screen that she looks at; INF looks into the camera.
var looks_at := Vector2.INF

var _player: PlayerController
var _clock: float = 0.0
var _turn: float = 0.0
var _aim_now: float = 0.4
var _borrowed: Transform3D
var _lens := CameraAttributesPractical.new()
var _light := SpotLight3D.new()
var _gaze: MenuGaze


func _init() -> void:
	_lens.dof_blur_far_enabled = true
	attributes = _lens
	# A soft light from beside the camera, so that her face is seen at night as well.
	_light.position = Vector3(-1.1, 0.9, 0.2)
	_light.spot_range = 6.0
	_light.spot_angle = 24.0
	_light.light_energy = 1.0
	_light.light_color = Color(0.95, 0.96, 1.0)
	_light.shadow_enabled = false
	add_child(_light)


## `can_pose` is false while she swims, falls, or fights; `game_view` is what the player saw.
func show_player(player: PlayerController, game_view: Camera3D, can_pose: bool) -> void:
	_player = player
	_clock = 0.0
	_aim_now = aim
	_borrowed = game_view.global_transform
	is_portrait = can_pose and _find_turn()
	fov = LENS if is_portrait else game_view.fov
	_light.visible = is_portrait
	_place()
	_light.look_at(player.global_position + Vector3.UP * CHEST)
	if is_portrait:
		_gaze = MenuGaze.new()
		_gaze.point = global_position
		var skeleton := player.get_node(^"VisualRoot/Character").find_children("*", "Skeleton3D")[0] as Skeleton3D
		skeleton.add_child(_gaze)
		# The hair must hang from the turned head, so its springs run later.
		skeleton.move_child(_gaze, skeleton.get_node(^"SpringBones").get_index())
	make_current()


func _exit_tree() -> void:
	if is_instance_valid(_gaze):
		_gaze.queue_free()


func _process(delta: float) -> void:
	if not current or _player == null:
		return
	_clock += delta
	_aim_now = lerpf(_aim_now, aim, 1.0 - exp(-CATCH_UP * delta))
	_place()
	if is_instance_valid(_gaze):
		_gaze.point = _looked_at()


func _looked_at() -> Vector3:
	if not looks_at.is_finite():
		return global_position
	# The height of her eyes on the screen is where she looks level.
	var level := unproject_position(_player.global_position + Vector3.UP * EYE_HEIGHT).y
	return project_position(Vector2(looks_at.x, level + (looks_at.y - level) * NOD), PAGE_DEPTH)


func _find_turn() -> bool:
	var space := _player.get_world_3d().direct_space_state
	var chest := _player.global_position + Vector3.UP * CHEST
	for turn in TURNS:
		var place := _portrait_place(turn)
		# A little farther than the camera, which must not stand in a wall.
		var query := PhysicsRayQueryParameters3D.create(chest, chest + (place - chest) * 1.12, 0xFFFFFFFF, [_player.get_rid()])
		if space.intersect_ray(query).is_empty():
			_turn = turn
			return true
	return false


func _portrait_place(turn: float) -> Vector3:
	var out := _player.facing_direction().rotated(Vector3.UP, deg_to_rad(turn))
	var place := _player.global_position + out * DISTANCE + Vector3.UP * HEIGHT
	place.y = maxf(place.y, _player.ground_height_at(place) + 0.5)
	return place


func _place() -> void:
	if is_portrait:
		var turn := _turn + sin(_clock * SWAY_PACE) * SWAY
		look_at_from_position(_portrait_place(turn), _player.global_position + Vector3.UP * LOOK_HEIGHT)
		fov = LENS + PUSH * pow(1.0 - minf(_clock / PUSH_TIME, 1.0), 3.0)
	else:
		global_transform = _borrowed
	# Turning the camera away puts her beside the page without moving it into a wall.
	var frame := get_viewport().get_visible_rect().size
	var reach := tan(deg_to_rad(fov) * 0.5) * frame.x / frame.y
	var seen := global_transform.affine_inverse() * (_player.global_position + Vector3.UP * CHEST)
	var now := atan2(seen.x, -seen.z)
	rotate(global_basis.y.normalized(), atan(_aim_now * reach) - now)
	_lens.dof_blur_far_distance = global_position.distance_to(_player.global_position) + 1.4
	_lens.dof_blur_far_transition = 9.0
	_lens.dof_blur_amount = BLUR * softness
	_lens.dof_blur_far_enabled = softness > 0.01
