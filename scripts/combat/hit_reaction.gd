class_name HitReaction
extends RefCounted
## Which clip shows a blow: a flinch or a stagger, away from the side that the blow came from.

const LIGHT := &"Hit"
const HEAVY := &"Hit_Heavy"


## `push` is the way the body is thrown and `facing` the way it looks.
static func clip_for(push: Vector3, facing: Vector3, is_heavy: bool) -> StringName:
	var base := HEAVY if is_heavy else LIGHT
	var way := Vector2(push.x, push.z)
	var ahead := Vector2(facing.x, facing.z)
	if way.length_squared() < 0.0001 or ahead.length_squared() < 0.0001:
		return base
	way = way.normalized()
	ahead = ahead.normalized()
	var along := way.dot(ahead)
	# Of the body itself: a character looks along +Z, so its left is +X.
	var left := way.dot(Vector2(ahead.y, -ahead.x))
	if absf(along) >= absf(left):
		return StringName(base + "_Back") if along > 0.0 else base
	return StringName(base + ("_Right" if left > 0.0 else "_Left"))


static func of_hit(hit: CombatHit, facing: Vector3) -> StringName:
	return clip_for(push_of(hit), facing, hit.impact > 1)


## The way a blow throws the body.
static func push_of(hit: CombatHit) -> Vector3:
	return hit.knockback if Vector2(hit.knockback.x, hit.knockback.z).length() > 0.05 else hit.sweep


static func is_reaction(clip: StringName) -> bool:
	return clip.begins_with(LIGHT)
