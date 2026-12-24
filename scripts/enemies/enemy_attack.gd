class_name EnemyAttack
extends Resource
## One attack of an enemy: when it may be used, how long each part lasts, where it strikes,
## and what it does. Times are seconds, distances metres, angles degrees.

## FAN is a slice of a circle round the enemy, LINE a lane ahead of it, SPOT a circle where
## the player stood when the aim was fixed, SHOT a projectile, AID mends companions, and
## ORDER sends companions to attack at once, beyond the usual turns.
enum Shape { FAN, LINE, SPOT, SHOT, AID, ORDER }

@export var id: StringName

@export_group("Choice")
## How often it is picked, next to the enemy's other attacks.
@export_range(0.0, 100.0, 0.1) var weight: float = 1.0
@export_range(0.0, 60.0, 0.1) var cooldown: float = 0.0
## It begins when the player is between these distances.
@export_range(0.0, 60.0, 0.1) var from_range: float = 0.0
@export_range(0.1, 60.0, 0.1) var to_range: float = 2.0
## Only below this share of its health; 1 is always. A second phase is made of these.
@export_range(0.0, 1.0, 0.05) var health_below: float = 1.0

@export_group("Time")
@export_range(0.0, 10.0, 0.01) var warning: float = 0.8
@export_range(0.01, 10.0, 0.01) var active: float = 0.15
## Parts of the active time that strike, from and to, when it strikes more than once. Each
## may hit again, or sends a projectile of its own. Empty is the whole active time.
@export var cuts: PackedVector2Array
@export_range(0.0, 10.0, 0.01) var recovery: float = 1.0
## The aim is fixed this long before the blow, so that a step aside works.
@export_range(0.0, 5.0, 0.01) var aim_fixed: float = 0.2

@export_group("Answer")
## The last part of the warning, when a melee hit turns the blow aside; 0 can only be dodged.
## A dodge works against everything.
@export_range(0.0, 2.0, 0.01) var parry_time: float = 0.35
@export_range(0.0, 500.0, 1.0) var parry_daze: float = 40.0
## No hit staggers the enemy out of it. A parry and a full daze bar still do.
@export var is_unstoppable: bool = false
## It vanishes as the warning begins and stands behind the player, whom the warning still
## gives its whole time.
@export var vanishes: bool = false
## Metres per second that it springs back at the start of the recovery.
@export_range(0.0, 40.0, 0.5) var hop_back: float = 0.0

@export_group("Blow")
@export var shape: Shape = Shape.FAN
## FAN: radius. LINE: length. SPOT, AID, and ORDER: radius. SHOT: how far it flies.
@export_range(0.1, 100.0, 0.1) var reach: float = 2.5
## FAN only: the whole angle; 360 strikes all round.
@export_range(1.0, 360.0, 1.0) var angle: float = 120.0
## LINE: the whole width. SHOT: the thickness of the projectile.
@export_range(0.05, 20.0, 0.05) var width: float = 1.0
## How far above or below the enemy it still strikes.
@export_range(0.1, 20.0, 0.1) var height: float = 1.4
@export_range(0.0, 1000.0, 1.0) var damage: float = 10.0
## 2 also shakes a player out of a heavy swing.
@export_range(0, 2) var impact: int = 1
@export_range(0.0, 40.0, 0.5) var knockback: float = 6.0
## Metres per second that the enemy moves forward during the blow.
@export_range(0.0, 40.0, 0.1) var lunge: float = 0.0
## It begins to move this long before the blow, at once with its full speed, as the step of
## a clip does. 0 gains speed only in the blow.
@export_range(0.0, 2.0, 0.01) var step_time: float = 0.0
## Shakes the view of a player nearby, even one it misses.
@export_range(0.0, 1.0, 0.05) var ground_shake: float = 0.0
## AID only: the share of their health that companions get back.
@export_range(0.0, 1.0, 0.01) var aid_share: float = 0.0
## ORDER only: how many companions it sends.
@export_range(1, 8) var order_count: int = 2
## SPOT only: the ground goes on hurting for this many seconds,
@export_range(0.0, 20.0, 0.5) var lingers: float = 0.0
## with this damage every half second.
@export_range(0.0, 100.0, 0.5) var linger_damage: float = 0.0

@export_group("Projectile")
@export_range(1.0, 100.0, 0.5) var shot_speed: float = 16.0
## Shown on the projectile; empty shows a plain ball.
@export_file("*.tscn", "*.glb") var shot_scene: String
## Turns per second, for a thrown weapon.
@export_range(0.0, 20.0, 0.5) var shot_spin: float = 0.0

@export_group("Look and sound")
## The blow of the enemy's weapon that shows this attack, by its id: its clip and frames.
@export var swing: StringName
## Names in EnemyData.cues for the moments of this attack. "warning" sounds as one that can be
## struck aside or as one that can only be dodged, by parry_time.
@export var warning_cue: StringName = &"warning"
@export var strike_cue: StringName


func suits(distance: float) -> bool:
	return distance >= from_range and distance <= to_range


## Whether a blow from a place along an aim reaches a point. SPOT is measured from `spot`.
func covers(from: Vector3, aim: Vector3, spot: Vector3, point: Vector3) -> bool:
	var gap := point - (spot if shape == Shape.SPOT else from)
	if absf(gap.y) > height:
		return false
	gap.y = 0.0
	match shape:
		Shape.FAN:
			var is_all_round := angle >= 360.0 or gap.length() < 0.01
			return gap.length() <= reach and (is_all_round or aim.angle_to(gap) <= deg_to_rad(angle * 0.5))
		Shape.LINE:
			var along := gap.dot(aim)
			return along >= 0.0 and along <= reach and (gap - aim * along).length() <= width * 0.5
		Shape.SPOT:
			return gap.length() <= reach
	return false


## Whether it helps companions instead of striking.
func is_help() -> bool:
	return shape == Shape.AID or shape == Shape.ORDER


## How far the lunge carries a body that gains speed at this rate.
func lunge_length(acceleration: float) -> float:
	if step_time > 0.0:
		return lunge * (step_time + active)
	var rise := minf(lunge / acceleration, active)
	return acceleration * rise * rise * 0.5 + lunge * (active - rise)


## Which cut strikes at a time since the blow began; -1 between two of them.
func cut_at(time: float) -> int:
	if cuts.is_empty():
		return 0
	for index in range(cuts.size()):
		if time >= cuts[index].x - 0.001 and time <= cuts[index].y:
			return index
	return -1


func problems(acceleration: float) -> PackedStringArray:
	var found := PackedStringArray()
	var name := "attack %s" % (id if not id.is_empty() else &"without an id")
	if id.is_empty():
		found.append("an attack has no id")
	if to_range <= from_range:
		found.append("%s ends its range (%.1f) before it begins (%.1f)" % [name, to_range, from_range])
	if parry_time > warning:
		found.append("%s can be parried for %.2f s, longer than its warning of %.2f s" % [name, parry_time, warning])
	if aim_fixed > warning:
		found.append("%s fixes its aim %.2f s early, before its warning of %.2f s begins" % [name, aim_fixed, warning])
	if step_time > aim_fixed + 0.001:
		found.append("%s steps %.2f s before the blow, but fixes its aim only %.2f s before" % [name, step_time, aim_fixed])
	for cut in cuts:
		if cut.y <= cut.x or cut.y > active + 0.01:
			found.append("%s has a cut outside its active time of %.2f s: %.2f to %.2f" % [name, active, cut.x, cut.y])
	if is_help():
		if shape == Shape.AID and aid_share <= 0.0:
			found.append("%s is an aid that mends nothing" % name)
		return found
	if lingers > 0.0 and (shape != Shape.SPOT or linger_damage <= 0.0):
		found.append("%s lingers, which needs the shape SPOT and some linger_damage" % name)
	if damage <= 0.0:
		found.append("%s does no damage" % name)
	# Shorter than this is faster than people react.
	if warning < 0.34:
		found.append("%s warns for %.2f s; a player needs 0.34 s to see it" % [name, warning])
	if shape == Shape.SHOT and parry_time > 0.0:
		found.append("%s is a projectile, which cannot be parried; set parry_time to 0" % name)
	var farthest := reach + lunge_length(acceleration)
	if shape != Shape.SPOT and not vanishes and farthest < to_range:
		found.append("%s begins at %.1f m but reaches only %.1f m" % [name, to_range, farthest])
	if not shot_scene.is_empty() and not ResourceLoader.exists(shot_scene):
		found.append("%s names a projectile scene that does not exist: %s" % [name, shot_scene])
	return found
