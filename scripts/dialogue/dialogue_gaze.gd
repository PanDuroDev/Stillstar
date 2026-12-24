class_name DialogueGaze
extends MenuGaze
## The gaze of somebody in a conversation: on the other's eyes, with the small glances away that
## keep a look from becoming a stare.

const LOOK_TIME := Vector2(2.2, 5.0)
const GLANCE_TIME := Vector2(0.35, 0.8)
const GLANCE := 0.22

## What the person looks at, before any glance.
var goal: Vector3
## Somebody who speaks looks away more often than somebody who listens.
var is_speaking: bool = false

## In degrees: a goal that is higher or lower draws the head only this far.
const HIGHEST := 20.0
const LOWEST := -24.0

var _until_change: float = 2.0
var _glance := Vector3.ZERO


func _process_modification_with_delta(delta: float) -> void:
	_until_change -= delta * (1.6 if is_speaking else 1.0)
	if _until_change <= 0.0:
		if _glance == Vector3.ZERO:
			_glance = Vector3(randf_range(-1.0, 1.0), randf_range(-0.7, 0.4), randf_range(-1.0, 1.0)) * GLANCE
			_until_change = randf_range(GLANCE_TIME.x, GLANCE_TIME.y)
		else:
			_glance = Vector3.ZERO
			_until_change = randf_range(LOOK_TIME.x, LOOK_TIME.y)
	point = _within_reach(goal + _glance)
	super(delta)


## The gaze replaces the tilt of a gesture, so this also keeps a gesture from bending the neck.
func _within_reach(wanted: Vector3) -> Vector3:
	var skeleton := get_skeleton()
	var head := skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(&"J_Bip_C_Head")).origin
	var way := wanted - head
	var flat := Vector2(way.x, way.z).length()
	way.y = clampf(way.y, flat * tan(deg_to_rad(LOWEST)), flat * tan(deg_to_rad(HIGHEST)))
	return head + way


func ahead() -> Vector3:
	var skeleton := get_skeleton()
	return _ahead(skeleton, skeleton.find_bone(&"J_Bip_C_Head"))
