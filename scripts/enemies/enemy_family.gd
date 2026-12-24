class_name EnemyFamily
extends Resource
## What an enemy is made of: which weapons bite, who answers its call, and when it runs away.

@export var id: StringName
@export var display_name: String
## How much of each kind of blow gets through, both health and daze. Above 1 is a weakness.
@export_range(0.1, 3.0, 0.05) var slash: float = 1.0
@export_range(0.1, 3.0, 0.05) var crush: float = 1.0
@export_range(0.1, 3.0, 0.05) var pierce: float = 1.0
## It runs once in its life when this share of its health is left; 0 never runs.
@export_range(0.0, 0.9, 0.05) var flee_below: float = 0.0
## Recordings of SoundBank for moments, over those of USUAL_CUES; an empty name is silence.
## notice, hurt, blocked, daze, fall, step, effort (a blow of its own), vanish, order, ordered,
## mended, and the two warnings.
@export var cues: Dictionary[StringName, StringName]

## What any body has. Only the warnings and their glint must stay the same for all, because the
## player learns their meaning: strike this one aside, or get away from it.
const USUAL_CUES: Dictionary[StringName, StringName] = {
	&"warning_parry": &"warning_parry", &"warning_dodge": &"warning_dodge", &"glint": &"glint",
	&"daze": &"daze", &"fall": &"break", &"blocked": &"shield_block", &"ordered": &"ordered", &"mended": &"mended",
}


func scale_for(kind: CombatHit.Kind) -> float:
	match kind:
		CombatHit.Kind.CRUSH:
			return crush
		CombatHit.Kind.PIERCE:
			return pierce
	return slash


func problems() -> PackedStringArray:
	var found := PackedStringArray()
	if id.is_empty():
		found.append("the family has no id")
	if minf(slash, minf(crush, pierce)) <= 0.0:
		found.append("family %s lets nothing of some blow through" % id)
	return found
