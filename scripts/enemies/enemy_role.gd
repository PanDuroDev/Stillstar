class_name EnemyRole
extends Resource
## The part an enemy plays in a group: where it stands, how it takes its turn, and whether it
## walks or flies.

## Each pool has its own turns, so one shooter and one blade may act together.
enum Pool { MELEE, RANGED }

@export var id: StringName
@export var display_name: String
@export var pool: Pool = Pool.MELEE
## Turns that one attack takes from the pool. One that takes them all attacks alone.
@export_range(1, 4) var slots: int = 1
## It backs away from a player nearer than this; 0 never does.
@export_range(0.0, 30.0, 0.5) var keeps_away: float = 0.0
## While others have the turn it waits this far outside its own attack range.
@export_range(0.0, 10.0, 0.5) var wait_gap: float = 2.0
## Metres above the ground; 0 walks. A flyer crosses water and gaps, and falls when dazed.
@export_range(0.0, 8.0, 0.1) var hover_height: float = 0.0


func problems() -> PackedStringArray:
	var found := PackedStringArray()
	if id.is_empty():
		found.append("the role has no id")
	if slots > EnemyDirector.POOL_SLOTS[pool]:
		found.append("role %s needs %d turns, but its pool has only %d" % [id, slots, EnemyDirector.POOL_SLOTS[pool]])
	return found
