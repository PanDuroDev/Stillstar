class_name EnemyWeapon
extends Resource
## One weapon of an enemy: its model, how it is held, how far it goes, and which blows suit it.
## Nothing here needs the enemy system; docs/enemy_weapons.md says how the two meet.

## RIGHT is one hand, BOTH two hands on one weapon, PAIR the same weapon in each hand, and
## SHIELD a second model in the left hand.
enum Hands { RIGHT, BOTH, PAIR, SHIELD }

## The clips that only enemies have. Characters get them under this name.
const CLIPS := "res://assets/animations/enemy_arms.res"
const CLIPS_NAME := &"arms"
const RIGHT_BONE := &"Weapon"
const LEFT_BONE := &"J_Bip_L_Hand"
## Where a handle's middle lies in the left hand of the T-pose, and how it points there.
const LEFT_PALM := Vector3(0.056, -0.027, 0.0)
const LEFT_ALONG := Vector3(0.3, 0.0, 1.0)

static var _materials: Dictionary[String, ShaderMaterial] = {}

@export var id: StringName
@export var display_name: String
## The character it is made for.
@export var owner: StringName
## The id of the role in a group that it suits: melee, heavy, skirmisher, or ranged.
@export var role: StringName
@export var model: PackedScene
## Only for SHIELD.
@export var left_model: PackedScene
@export var hands: Hands = Hands.RIGHT

@export_group("Clips")
## Clips that begin with "arms/" come from CLIPS, the others from the character itself.
@export var idle_clip: StringName
@export var run_clip: StringName
## Empty walks with bare hands' swing.
@export var walk_clip: StringName
## Played while its bearer is dazed; empty is the clip everyone has.
@export var dazed_clip: StringName
## SHIELD only: a blow that the shield takes.
@export var block_clip: StringName
## Guns only.
@export var reload_clip: StringName

@export_group("Measures")
## The farthest point from the grip.
@export var reach: float = 0.8
## The cutting line, from its near to its far end, for a trail and for tests against bodies.
@export var edge_from: Vector3
@export var edge_to: Vector3
## Where shots, bolts, and flames leave.
@export var muzzle: Vector3

@export_group("Use")
@export var attacks: Array[EnemyWeaponAttack]
## Names of SoundBank.
## As it is raised for a blow, under the warning.
@export var ready_sound: StringName
@export var swing_sound: StringName


func is_gun() -> bool:
	return muzzle != Vector3.ZERO


## Gives a character the clips that only enemies have.
static func teach(player: AnimationPlayer) -> void:
	if not player.has_animation_library(CLIPS_NAME):
		player.add_animation_library(CLIPS_NAME, load(CLIPS) as AnimationLibrary)


## Puts the weapon in the hands of a character; returns the holders, right hand first.
func hold(skeleton: Skeleton3D) -> Array[BoneAttachment3D]:
	var holders: Array[BoneAttachment3D] = [_attach(skeleton, RIGHT_BONE, model)]
	var second := model if hands == Hands.PAIR else left_model
	if second != null:
		var holder := _attach(skeleton, LEFT_BONE, second)
		(holder.get_child(0) as Node3D).transform = left_hold(skeleton)
		holders.append(holder)
	return holders


## The place of a weapon in the left hand: the right hand's hold, mirrored.
static func left_hold(skeleton: Skeleton3D) -> Transform3D:
	var along := LEFT_ALONG.normalized()
	var edge := Vector3(LEFT_ALONG.z, 0.0, -LEFT_ALONG.x).normalized()
	var turned := skeleton.get_bone_global_rest(skeleton.find_bone(LEFT_BONE)).basis.inverse()
	return Transform3D(turned * Basis(along.cross(edge), along, edge), turned * LEFT_PALM)


func _attach(skeleton: Skeleton3D, bone: StringName, scene: PackedScene) -> BoneAttachment3D:
	var holder := BoneAttachment3D.new()
	skeleton.add_child(holder)
	holder.bone_name = bone
	var made := scene.instantiate() as Node3D
	holder.add_child(made)
	dress(made)
	return holder


## Gives a model the game's drawn look; all enemies' weapons share three materials.
static func dress(made: Node3D) -> void:
	for part: MeshInstance3D in made.find_children("*", "MeshInstance3D", true, false) + ([made] if made is MeshInstance3D else []):
		for surface in range(part.mesh.get_surface_count()):
			part.set_surface_override_material(surface, _material(part.mesh.surface_get_material(surface).resource_name))


static func _material(role_name: String) -> ShaderMaterial:
	if not _materials.has(role_name):
		var material := ShaderMaterial.new()
		material.shader = WeaponModel.TOON
		material.set_shader_parameter(&"glow", WeaponModel.GLOWS.get(role_name, 0.0))
		if role_name != "Design_glow":
			var outline := ShaderMaterial.new()
			outline.shader = WeaponModel.OUTLINE
			material.next_pass = outline
		_materials[role_name] = material
	return _materials[role_name]


## What is wrong with this file, in words; empty when it is sound.
func problems() -> PackedStringArray:
	var found := PackedStringArray()
	var wanted := {
		"id": id.is_empty(), "display_name": display_name.is_empty(), "owner": owner.is_empty(), "role": role.is_empty(),
		"model": model == null, "idle_clip": idle_clip.is_empty(), "run_clip": run_clip.is_empty(),
	}
	for part: String in wanted:
		if wanted[part]:
			found.append("it has no %s" % part)
	if (hands == Hands.SHIELD) != not block_clip.is_empty():
		found.append("block_clip belongs to SHIELD, and only to it")
	if (hands == Hands.SHIELD) != (left_model != null):
		found.append("left_model belongs to SHIELD, and only to it")
	if is_gun() and reload_clip.is_empty():
		found.append("it has a muzzle but no reload_clip")
	if not is_gun() and edge_from.distance_to(edge_to) < 0.05:
		found.append("it has neither an edge nor a muzzle")
	if maxf(edge_from.length(), edge_to.length()) > reach + 0.01:
		found.append("its edge goes farther than its reach")
	if attacks.is_empty():
		found.append("it has no attacks")
	var ids: Array[StringName] = []
	for attack in attacks:
		if attack == null:
			found.append("an entry of attacks is empty")
			continue
		found.append_array(attack.problems())
		if ids.has(attack.id):
			found.append("two attacks are named %s" % attack.id)
		ids.append(attack.id)
		if attack.is_left and hands != Hands.PAIR and hands != Hands.SHIELD:
			found.append("attack %s strikes with an empty left hand" % attack.id)
		if attack.shape == EnemyWeaponAttack.Shape.SHOT and not is_gun() and not attack.empties_hand:
			found.append("attack %s shoots, but there is no muzzle and nothing is thrown" % attack.id)
	return found
