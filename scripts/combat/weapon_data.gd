class_name WeaponData
extends Resource
## Everything that makes one weapon: its look, stance, and either its attacks or its shots.

const BARE_REACH := 0.32

@export var id: StringName
@export var display_name: String
@export var model: PackedScene
@export var damage_kind := CombatHit.Kind.SLASH
## Fists: no model, no attack in the air, and no ultimate. Every attack names its limb.
@export var is_bare: bool = false

@export_group("Stance")
@export var idle_clip: StringName
@export var run_clip: StringName
## Empty walks with the stance's arms.
@export var walk_clip: StringName
## How it comes into the hand and leaves it; the legs go their own way meanwhile.
@export var draw_clip: StringName
@export var stow_clip: StringName
## The frame of the drawing clip in which the hand has hold of the weapon. Until then it hangs.
@export var draw_frame: int = 13
## The frame of the stow clip that has the weapon where it hangs.
@export var stow_frame: int = 20
## The stance that takes a blow on the weapon, and the shove of it. Empty for guns and fists.
@export var guard_clip: StringName
@export var guard_hit_clip: StringName
## A blow too heavy for the guard, and one that was struck aside in time.
@export var guard_break_clip: StringName
@export var parry_clip: StringName

@export_group("Melee")
## The cutting part of the blade, measured from the grip.
@export var blade_start: float = 0.15
@export var blade_end: float = 0.83
@export var blade_radius: float = 0.18
@export var combo: Array[AttackData]
@export var heavy: AttackData
@export var dash: AttackData
@export var ultimate: AttackData
## The heavy attack in the air: a fall that ends in a blow on the ground.
@export var plunge: AttackData

@export_group("Sound")
## Names of SoundBank.
@export var draw_sound: StringName = &"draw"
@export var swing_sound: StringName = &"swing_light"
@export var heavy_swing_sound: StringName = &"swing_heavy"
@export var hit_sound: StringName = &"hit_light"
@export var heavy_hit_sound: StringName = &"hit_heavy"
@export var ultimate_sound: StringName = &"ultimate"

@export_group("Gun")
@export var muzzle: Vector3
@export var magazine_size: int = 0
@export var is_automatic: bool = false
@export_range(0.02, 2.0, 0.01) var shot_interval: float = 0.2
@export var shot_damage: float = 10.0
@export var shot_daze: float = 2.0
@export var weak_point_multiplier: float = 1.8
@export var shot_range: float = 90.0
## Cone half-angles in degrees: from the hip, aimed, added per shot, and at most added.
@export var hip_spread: float = 2.0
@export var aim_spread: float = 0.3
@export var spread_per_shot: float = 0.3
@export var maximum_added_spread: float = 2.0
## Degrees the camera climbs per shot.
@export var recoil: float = 0.4
## While aiming, a shot that passes a target within this angle still finds it.
@export var magnet_angle: float = 1.3
@export var aim_clip: StringName
@export var aim_frame: float = 0.0
@export var fire_clip: StringName
## Frames that the pose follows one shot; the next shot may cut it short.
@export var fire_length: float = 18.0
## Degrees the barrel jumps up in the hands; only for the eye, the shot has already left.
@export var barrel_climb: float = 0.0
@export var shot_sound: StringName
## Frame where each successive shot starts in the fire clip.
@export var fire_frames: PackedFloat32Array
@export var reload_clip: StringName
@export_range(0.5, 3.0, 0.05) var reload_speed: float = 1.2
## Frames when the magazine leaves the gun, falls, is taken from the hip, and is seated.
@export var magazine_out: float = 0.0
@export var magazine_dropped: float = 0.0
@export var magazine_taken: float = 0.0
@export var magazine_seated: float = 0.0
@export var ultimate_shots: int = 0
@export var ultimate_interval: float = 0.08
@export var ultimate_damage_multiplier: float = 2.0
@export_range(0.0, 1.0, 0.05) var aim_move_scale: float = 0.6

@export_group("Scope")
## Magnifications of the scope, weakest first. Without any, aiming only moves to the shoulder.
@export var scope_zooms: PackedFloat32Array
## Seconds of standing still in the scope until a shot is focused.
@export var focus_time: float = 0.0
@export var focus_multiplier: float = 1.0
## How many targets a focused shot passes through before the one that stops it.
@export var focus_pierce: int = 0


## The colours of its cuts and shots.
func tone() -> EffectTone:
	return EffectPalette.tone(id)


## How far from the body a blow is aimed to land, before the room that bodies need.
func reach() -> float:
	return BARE_REACH if is_bare else blade_end * 0.8


func is_gun() -> bool:
	return magazine_size > 0


## Every blow that it has.
func attacks() -> Array[AttackData]:
	var all: Array[AttackData] = combo + ([heavy, dash, ultimate, plunge] as Array[AttackData])
	return all.filter(func(attack: AttackData) -> bool: return attack != null)


func has_scope() -> bool:
	return not scope_zooms.is_empty()


func is_valid() -> bool:
	if id.is_empty() or (model == null) != is_bare or idle_clip.is_empty() or run_clip.is_empty():
		return false
	if is_gun():
		return (
			shot_damage > 0.0 and not fire_frames.is_empty() and not reload_clip.is_empty()
			and magazine_out <= magazine_dropped and magazine_dropped <= magazine_taken
			and magazine_taken < magazine_seated and ultimate_shots > 0
			and not shot_sound.is_empty()
		)
	if combo.is_empty() or combo.has(null) or heavy == null or dash == null or not is_bare and (ultimate == null or plunge == null):
		return false
	for attack in attacks():
		if not attack.is_valid() or attack.limb.is_empty() == is_bare:
			return false
	return blade_end > blade_start
