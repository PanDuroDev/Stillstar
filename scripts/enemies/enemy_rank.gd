class_name EnemyRank
extends Resource
## How much an enemy matters in a fight. Everything a rank changes is one of these numbers.

@export var id: StringName
@export var display_name: String
@export_range(0.1, 100.0, 0.1) var health_scale: float = 1.0
@export_range(0.1, 20.0, 0.1) var daze_scale: float = 1.0
@export_range(0.1, 10.0, 0.05) var damage_scale: float = 1.0
## Seconds it stays open after its daze bar fills.
@export_range(0.5, 20.0, 0.5) var daze_seconds: float = 5.0
## Seconds after a stagger in which it cannot be staggered again, so it cannot be held down.
@export_range(0.0, 20.0, 0.1) var stagger_rest: float = 0.0
## How much farther from home it follows.
@export_range(0.5, 5.0, 0.1) var leash_scale: float = 1.0
@export_range(0.1, 240.0, 0.1) var respawn_minutes: float = 5.0
## Its share of the living enemies allowed near the player.
@export_range(1, 20) var budget_cost: int = 1
## The interface shows one large bar for it instead of a small one over its head.
@export var has_boss_bar: bool = false


func problems() -> PackedStringArray:
	var found := PackedStringArray()
	if id.is_empty():
		found.append("the rank has no id")
	if health_scale <= 0.0 or daze_scale <= 0.0 or damage_scale <= 0.0:
		found.append("rank %s has a scale of zero or less" % id)
	return found
