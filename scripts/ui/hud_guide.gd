class_name HudGuide
extends HudPart
## The chosen target in the world: a sign above it with the distance, or at the edge of the
## screen when the view looks elsewhere.

## Clear of the small map, the portraits, and the weapons with the rack above them.
const MARGIN := Vector2(272.0, 264.0)
## The sign floats this far above the ground there.
const LIFT := 3.0
## Closer than this the player sees the place itself.
const NEAR := 14.0

var tone := UiStyle.LIME
var near: float = NEAR
var atlas: WorldAtlas

var _at := Vector2.ZERO
var _is_outside: bool = false
var _way := Vector2.ZERO
var _goal: MapMark
var _gap: float = 0.0


func _init() -> void:
	super()
	set_anchors_preset(Control.PRESET_FULL_RECT)


func update(delta: float, wanted: float) -> void:
	if atlas == null:
		atlas = WorldAtlas.of(self)
	_goal = _find_goal() if atlas != null else null
	var camera := get_viewport().get_camera_3d()
	if _goal == null or camera == null:
		hide_now()
		return
	_gap = MapLand.place_of(atlas.player.global_position).distance_to(_goal.place())
	_look(camera)
	refresh(delta, wanted if _gap > near else 0.0, [_goal.id, Vector2i(_at.round()), roundi(_gap), _is_outside, _goal.shape, _goal.tint])


func _find_goal() -> MapMark:
	return atlas.target()


func _look(camera: Camera3D) -> void:
	var point := _goal.point + Vector3.UP * LIFT
	var middle := size * 0.5
	var room := middle - MARGIN
	var seen := camera.unproject_position(point) - middle
	var is_behind := camera.is_position_behind(point)
	if is_behind:
		# Turned round, the place lies on the other side of the screen, and low.
		seen = -seen
		seen.y = absf(seen.y)
		if seen.length() < 1.0:
			seen = Vector2.DOWN
	var share := minf(room.x / maxf(absf(seen.x), 0.001), room.y / maxf(absf(seen.y), 0.001))
	_is_outside = is_behind or share < 1.0
	_way = seen.normalized()
	_at = middle + (seen * share if _is_outside else seen)


func _draw() -> void:
	if _goal == null:
		return
	if _goal.is_pin():
		MapIcon.draw(self, _goal, _at, true, 0.0, 11.0)
	else:
		UiStyle.rimmed(self, HudMinimap.diamond(_at, 9.0), tone)
	if _is_outside:
		var tip := _at + _way * 30.0
		var side := _way.orthogonal() * 8.0
		UiStyle.rimmed(self, PackedVector2Array([tip, tip - _way * 11.0 + side, tip - _way * 11.0 - side]), tone)
	var text := MapIcon.distance_text(_gap)
	UiStyle.write(self, _at + Vector2(-UiStyle.text_width(text, UiStyle.SMALL) * 0.5, 32.0 if _way.y < 0.7 or not _is_outside else -20.0), text, UiStyle.SMALL, UiStyle.PAPER, UiStyle.RIM)
