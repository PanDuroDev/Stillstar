class_name EnemyManner
extends Resource
## How an enemy carries itself in a fight, beyond the attacks that its data lists. The same
## tree runs for all; these numbers make one stalk, another mock, and a third stand her ground.

@export var id: StringName

@export_group("While it waits for its turn")
## How often it chooses each way against the others; 0 never does.
@export_range(0.0, 10.0, 0.5) var circles: float = 5.0
@export_range(0.0, 10.0, 0.5) var holds: float = 1.5
## A step in that is no attack, and back again.
@export_range(0.0, 10.0, 0.5) var feints: float = 1.5
## Runs to where the player does not look.
@export_range(0.0, 10.0, 0.5) var flanks: float = 1.0
@export_range(0.0, 10.0, 0.5) var taunts: float = 0.5
## Of its running speed.
@export_range(0.1, 1.0, 0.05) var circle_pace: float = 0.35

@export_group("Under pressure")
## Chance to hop away from a heavy blow that comes.
@export_range(0.0, 1.0, 0.05) var dodges: float = 0.15
## Chance to break the line of sight when a gun rests on it, and after shots of its own.
@export_range(0.0, 1.0, 0.05) var covers: float = 0.2
## Follows a shooter beyond its usual reach, and does not shrink when a companion falls.
@export_range(0.0, 1.0, 0.05) var courage: float = 0.5
## Once in its life it goes behind cover when this share of its health is left.
@export_range(0.0, 0.9, 0.05) var falls_back_below: float = 0.0
## Comes closer while the player reloads or heals.
@export var presses: bool = true


func problems() -> PackedStringArray:
	var found := PackedStringArray()
	if id.is_empty():
		found.append("the manner has no id")
	if circles + holds <= 0.0:
		found.append("manner %s has nothing to do when it can neither feint, flank, nor taunt" % id)
	return found
