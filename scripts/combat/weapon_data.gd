class_name WeaponData
extends Resource
## Everything that makes one weapon: its look, stance, and either its attacks or its shots.

@export var id: StringName
@export var display_name: String
@export var model: PackedScene
@export var damage_kind := CombatHit.Kind.SLASH
@export var trail_color: Color = Color(0.72, 1.0, 0.1)

@export_group("Stance")
@export var idle_clip: StringName
@export var run_clip: StringName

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
@export var aim_clip: StringName
@export var aim_frame: float = 0.0
@export var fire_clip: StringName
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


func is_gun() -> bool:
	return magazine_size > 0


func is_valid() -> bool:
	if id.is_empty() or model == null or idle_clip.is_empty() or run_clip.is_empty():
		return false
	if is_gun():
		return (
			shot_damage > 0.0 and not fire_frames.is_empty() and not reload_clip.is_empty()
			and magazine_out <= magazine_dropped and magazine_dropped <= magazine_taken
			and magazine_taken < magazine_seated and ultimate_shots > 0
		)
	if combo.is_empty() or heavy == null or dash == null or ultimate == null or plunge == null:
		return false
	for attack: AttackData in combo + [heavy, dash, ultimate, plunge] as Array[AttackData]:
		if attack == null or not attack.is_valid():
			return false
	return blade_end > blade_start
