class_name EnemyData
extends Resource
## Everything that makes one kind of enemy. A new enemy is a new file of this, a scene that
## shows it, and nothing else.

enum Hours { ANY, DAY, NIGHT }

const TEMPERATE := 1
const SNOW := 2
const DESERT := 4
const COAST := 8
const CITY := 16
const EVERYWHERE := 31

@export var id: StringName
@export var display_name: String
## A scene whose root is an Enemy. A path, because the scene may name this file.
@export_file("*.tscn") var scene_path: String

@export_group("Classification")
@export var rank: EnemyRank
@export var family: EnemyFamily
@export var role: EnemyRole
@export var size: EnemySize

@export_group("Home")
## Where spawners may place it. The first four are in the order of ClimateField.Climate.
@export_flags("Temperate", "Snow", "Desert", "Coast", "City") var habitats: int = EVERYWHERE
@export var hours: Hours = Hours.ANY
## Spells of BiomeWeather that bring it out; empty is any weather.
@export var weathers: Array[StringName]

@export_group("Body")
## Before rank and level; see EnemyScaling.
@export_range(1.0, 100000.0, 1.0) var health: float = 100.0
## Before rank; 0 cannot be dazed.
@export_range(0.0, 10000.0, 1.0) var daze_limit: float = 60.0
## What it lets through instead of its family's shares, by kind of blow.
@export var own_scales: Dictionary[CombatHit.Kind, float]
## Shots above this share of its height strike a weak point; 1 has none there.
@export_range(0.0, 1.0, 0.01) var weak_above: float = 1.0
## Further weak points as balls: place in x, y, z, with -z ahead of it, and radius in w.
@export var weak_points: PackedVector4Array
## Share of the damage of blows from ahead that a shield lets through while it does not
## attack. Daze comes through in full, and so does a parry.
@export_range(0.05, 1.0, 0.05) var front_scale: float = 1.0

@export_group("Movement")
@export_range(0.0, 30.0, 0.1) var walk_speed: float = 1.8
@export_range(0.0, 30.0, 0.1) var run_speed: float = 4.0
@export_range(1.0, 200.0, 1.0) var acceleration: float = 24.0
@export_range(0.05, 5.0, 0.05) var stagger_time: float = 0.4

@export_group("Senses")
@export_range(0.0, 200.0, 0.5) var sight_range: float = 18.0
## The whole angle that it sees.
@export_range(1.0, 360.0, 1.0) var sight_angle: float = 130.0
@export var sees_through_cover: bool = false
## Leaves a player with empty hands alone.
@export var only_if_armed: bool = false
## 1 hears as far as a sound carries; 0 is deaf.
@export_range(0.0, 5.0, 0.1) var hearing: float = 1.0
## Seconds in sight before it is sure; 0 attacks at once.
@export_range(0.0, 10.0, 0.1) var notice_time: float = 0.6
## Companions of its family this near join in.
@export_range(0.0, 100.0, 0.5) var call_range: float = 14.0

@export_group("Behaviour")
## Walks about within this distance of its home; 0 stays.
@export_range(0.0, 60.0, 0.5) var patrol_radius: float = 0.0
## Gives up on a player farther away than this,
@export_range(1.0, 300.0, 1.0) var lose_range: float = 30.0
## or this far from its home, before the rank's scale,
@export_range(1.0, 500.0, 1.0) var leash: float = 40.0
## or when it has not seen the player for this many seconds.
@export_range(0.5, 60.0, 0.5) var memory: float = 6.0
@export var attacks: Array[EnemyAttack]
## How it waits, dodges, takes cover, and shows off.
@export var manner: EnemyManner = preload("res://resources/enemies/manners/plain.tres")
## A leader: while it fights, companions of its family within this distance get one more turn
## in each pool, and they falter when it falls. 0 leads nobody.
@export_range(0.0, 100.0, 1.0) var leads_range: float = 0.0

@export_group("Model")
## For CharacterEnemy: a character with a Skeleton3D and an AnimationPlayer.
@export_file("*.scn", "*.tscn") var model_path: String
## What it fights with: the models, the stance, and the clip of every attack that names a
## `swing` of it.
@export var weapon: EnemyWeapon
## The face it makes in a fight: Angry, Smile, or Surprise.
@export var expression: StringName = &"Angry"

@export_group("Look and sound")
## Recordings of SoundBank for moments, over those of its family; an empty name is silence.
## See EnemyFamily. An attack may name further ones.
@export var cues: Dictionary[StringName, StringName]
## How high its voice lies against the recordings, so that several share them.
@export_range(0.5, 2.0, 0.01) var voice_pitch: float = 1.0
## How long the body stays after it falls.
@export_range(0.0, 60.0, 0.1) var remains_time: float = 1.2


func scale_for(kind: CombatHit.Kind) -> float:
	return own_scales.get(kind, family.scale_for(kind))


func sound_for(moment: StringName) -> StringName:
	return cues.get(moment, family.cues.get(moment, EnemyFamily.USUAL_CUES.get(moment, &"")))


## The light of its cuts, tricks, and fire.
func tone() -> EffectTone:
	return EffectPalette.tone(weapon.owner if weapon != null else &"machine" if family != null and family.id == &"machine" else &"plain")


func swing_of(attack: EnemyAttack) -> EnemyWeaponAttack:
	if weapon != null and not attack.swing.is_empty():
		for one in weapon.attacks:
			if one.id == attack.swing:
				return one
	return null


func lives_at(habitat: int, is_night: bool, weather: StringName) -> bool:
	if habitats & habitat == 0:
		return false
	if hours != Hours.ANY and is_night != (hours == Hours.NIGHT):
		return false
	return weathers.is_empty() or weather.is_empty() or weathers.has(weather)


## The farthest place from which any of its attacks begins.
func attack_range() -> float:
	var farthest := 0.0
	for attack in attacks:
		if not attack.is_help():
			farthest = maxf(farthest, attack.to_range)
	return farthest


## What is wrong with this file, in words; empty when it is sound.
func problems() -> PackedStringArray:
	var found := PackedStringArray()
	if id.is_empty():
		found.append("it has no id")
	if display_name.is_empty():
		found.append("it has no display_name")
	if scene_path.is_empty() or not ResourceLoader.exists(scene_path):
		found.append("scene_path names no scene: '%s'" % scene_path)
	for part: Array in [[&"rank", rank], [&"family", family], [&"role", role], [&"size", size], [&"manner", manner]]:
		if part[1] == null:
			found.append("it has no %s" % part[0])
		else:
			found.append_array(part[1].problems())
	if habitats & EVERYWHERE == 0:
		found.append("it has no habitat, so it can appear nowhere")
	for weather in weathers:
		if not BiomeWeather.KINDS.has(weather):
			found.append("there is no weather named %s" % weather)
	for kind in own_scales:
		if own_scales[kind] <= 0.0:
			found.append("own_scales lets nothing of %s through" % CombatHit.Kind.find_key(kind))
	if run_speed < walk_speed:
		found.append("it runs slower (%.1f) than it walks (%.1f)" % [run_speed, walk_speed])
	if lose_range < sight_range:
		found.append("lose_range (%.1f) is shorter than sight_range (%.1f), so it would turn back at once" % [lose_range, sight_range])
	if leash < sight_range:
		found.append("leash (%.1f) is shorter than sight_range (%.1f), so it would turn back at once" % [leash, sight_range])
	if weapon != null:
		for problem in weapon.problems():
			found.append("weapon %s: %s" % [weapon.id, problem])
	if not model_path.is_empty() and not ResourceLoader.exists(model_path):
		found.append("model_path names no scene: '%s'" % model_path)
	if attacks.is_empty():
		found.append("it has no attacks")
	var ids: Array[StringName] = []
	for attack in attacks:
		if attack == null:
			found.append("an entry of attacks is empty")
			continue
		found.append_array(attack.problems(acceleration))
		if ids.has(attack.id):
			found.append("two attacks are named %s" % attack.id)
		ids.append(attack.id)
		if not attack.swing.is_empty():
			found.append_array(_swing_problems(attack))
	if role != null and not attacks.has(null) and attack_range() > 0.0 and attack_range() <= role.keeps_away:
		found.append("its attacks end at %.1f m, but the role %s keeps %.1f m away" % [attack_range(), role.id, role.keeps_away])
	if not attacks.is_empty() and not attacks.has(null) and attacks.all(func(attack: EnemyAttack) -> bool: return attack.health_below < 1.0):
		found.append("every attack waits for lost health, so it cannot begin a fight")
	return found


func _swing_problems(attack: EnemyAttack) -> PackedStringArray:
	var found := PackedStringArray()
	var swing := swing_of(attack)
	if swing == null:
		found.append("attack %s names the swing %s, which its weapon does not have" % [attack.id, attack.swing])
		return found
	var is_near := attack.shape == EnemyAttack.Shape.FAN or attack.shape == EnemyAttack.Shape.LINE
	if is_near and swing.is_contact and attack.reach > swing.reach + 0.01:
		found.append("attack %s strikes %.2f m far, but its weapon goes only %.2f m" % [attack.id, attack.reach, swing.reach])
	var wind_up := (swing.cuts[0].x - swing.start_frame) / EnemyWeaponAttack.FRAME_RATE
	if attack.warning < wind_up - 0.001 and not attack.is_help():
		found.append("attack %s warns for %.2f s, less than the %.2f s that its clip winds up" % [attack.id, attack.warning, wind_up])
	return found


## Tells the developer about a broken file, by its name. True when it is sound.
func report() -> bool:
	var found := problems()
	if not found.is_empty():
		push_error("Enemy data %s: %s." % [resource_path if not resource_path.is_empty() else String(id), "; ".join(found)])
	return found.is_empty()
