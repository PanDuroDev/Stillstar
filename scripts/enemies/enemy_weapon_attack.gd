class_name EnemyWeaponAttack
extends Resource
## A suggestion for one blow with an EnemyWeapon: which part of a clip it is, when it cuts, and
## what it covers. Frames are at 60 per second, times seconds, distances metres, angles degrees.

const FRAME_RATE := 60.0
## The first four shapes of the enemy system's attacks, in the same order.
enum Shape { FAN, LINE, SPOT, SHOT }

@export var id: StringName
@export var clip: StringName
@export var start_frame: float = 0.0
@export var end_frame: float = 60.0
## The wind-up waits in this pose until the warning is nearly over.
@export var hold_frame: float = 0.0
## Shows the way back to the guard from the pose of end_frame.
@export var rest_clip: StringName
## Pairs of frames between which it cuts, or a shot or a throw leaves the hand.
@export var cuts: PackedVector2Array
## From the first move to the first cut. It must leave time to reach the pose and to strike.
@export_range(0.0, 10.0, 0.05) var warning: float = 0.8
## The last part of the warning, when a melee hit turns it aside; 0 can only be dodged.
@export_range(0.0, 2.0, 0.05) var parry_time: float = 0.35
## Of the enemy's usual damage, for each cut.
@export_range(0.0, 10.0, 0.05) var damage_scale: float = 1.0

@export_group("Place")
@export var shape: Shape = Shape.FAN
## From the middle of the body: radius of FAN and SPOT, length of LINE, flight of SHOT.
@export_range(0.1, 100.0, 0.05) var reach: float = 1.5
@export_range(1.0, 360.0, 1.0) var angle: float = 120.0
@export_range(0.05, 20.0, 0.05) var width: float = 1.0
@export_range(0.0, 60.0, 0.1) var from_range: float = 0.0
@export_range(0.1, 60.0, 0.1) var to_range: float = 2.0
## How far the clip carries the body from its start to the end of the last cut.
@export_range(0.0, 10.0, 0.05) var travel: float = 0.0
## The weapon itself touches the target; otherwise fire, air, or a shot does.
@export var is_contact: bool = true
## The left hand strikes first: a shield.
@export var is_left: bool = false
## The weapon leaves the hand at the first cut and is back at the end.
@export var empties_hand: bool = false
## Shows how the thrown weapon comes back, and the frame when the hand closes on it.
@export var catch_clip: StringName
@export var catch_frame: float = 0.0

@export_group("Sound")
## Names of SoundBank. The blow as it lands on the player; for fire, air, and shots, as it leaves.
@export var strike_sound: StringName
## Where the blow meets the ground, or where a shot ends.
@export var blast_sound: StringName
## A loop of assets/audio/ambience for ground that goes on hurting.
@export var linger_sound: StringName


## The clip's frame at a time since the warning began: up to the pose, wait, and strike so that
## the first cut begins exactly when the warning ends.
func frame_at(time: float) -> float:
	var strike := cuts[0].x + (time - warning) * FRAME_RATE
	return clampf(maxf(minf(start_frame + time * FRAME_RATE, hold_frame), strike), start_frame, end_frame)


func problems() -> PackedStringArray:
	var found := PackedStringArray()
	var name := "attack %s" % (id if not id.is_empty() else &"without an id")
	if id.is_empty():
		found.append("an attack has no id")
	if clip.is_empty():
		found.append("%s has no clip" % name)
	if cuts.is_empty():
		found.append("%s never cuts" % name)
		return found
	var last := hold_frame
	for cut in cuts:
		if cut.x < last or cut.y <= cut.x:
			found.append("%s has cuts out of order at frame %d" % [name, cut.x])
		last = cut.y
	if hold_frame < start_frame or last > end_frame:
		found.append("%s has frames outside its part of the clip" % name)
	if warning < (cuts[0].x - start_frame) / FRAME_RATE:
		found.append("%s warns for %.2f s, less than its wind-up takes" % [name, warning])
	# Shorter than this is faster than people react.
	if warning < 0.34:
		found.append("%s warns for %.2f s; a player needs 0.34 s to see it" % [name, warning])
	if parry_time > warning:
		found.append("%s can be parried for longer than it warns" % name)
	if not is_contact and parry_time > 0.0:
		found.append("%s does not touch with the weapon, so it cannot be parried" % name)
	if empties_hand == catch_clip.is_empty():
		found.append("%s throws a weapon and needs a catch_clip, or has one and throws nothing" % name)
	if damage_scale <= 0.0:
		found.append("%s does no damage" % name)
	if to_range <= from_range:
		found.append("%s ends its range before it begins" % name)
	if shape != Shape.SPOT and reach + travel < to_range:
		found.append("%s begins at %.1f m but reaches only %.1f m" % [name, to_range, reach + travel])
	return found
