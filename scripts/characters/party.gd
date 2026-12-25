class_name Party
extends Node
## The characters that the player can switch between. All of them share one skeleton, so a
## switch exchanges the body, hair, and cloth on it, and the controller never notices. Each
## member has her own weapons and her own health; energy belongs to all.

signal switched(index: int)

const ACTION := &"next_character"
## A press during an attack or a dodge waits this long for its end.
const PATIENCE := 0.6
const REST := 0.7
## Health per second for those who wait.
const HEALING := 4.0

@export var members: Array[PartyMember]
@export var combat_path: NodePath = ^"../Combat"
@export var character_path: NodePath = ^"../VisualRoot/Character"

var active: int = 0
## Every weapon of the player scene, from which each member takes hers.
var arsenal: Array[WeaponData] = []
## Pictures for the interface; null until one has been taken.
var portraits: Array[Texture2D] = []

var _health := PackedFloat32Array()
## Which of her weapons each member held last.
var _held := PackedInt32Array()
## What each waiting member wears, outside the tree. The active one's entry is empty.
var _wardrobe: Array[Array] = []
var _rests: Array[Dictionary] = []
var _is_ready: Array[bool] = []
var _wanted: int = -1
var _patience_left: float = 0.0
var _rest_left: float = 0.0

@onready var _combat: PlayerCombat = get_node(combat_path) as PlayerCombat
@onready var _character: Node3D = get_node(character_path) as Node3D
@onready var _skeleton: Skeleton3D = _character.get_node(^"Skeleton3D") as Skeleton3D


func _ready() -> void:
	# The pictures are taken while the title still holds the world.
	process_mode = Node.PROCESS_MODE_ALWAYS
	members = members.filter(func(member: PartyMember) -> bool: return member != null and member.is_present())
	for index in range(members.size()):
		_health.append(1.0)
		_wardrobe.append([])
		_rests.append({})
		_is_ready.append(index == active)
		portraits.append(null)
	_held.resize(members.size())
	arsenal = _combat.weapons
	if members.size() > 1:
		_combat.weapons = weapons_of(active)
		_prepare.call_deferred()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for parts in _wardrobe:
			for part: Node in parts:
				part.free()


## Loads the members one after the other, without stopping the game.
func _prepare() -> void:
	for index in range(members.size()):
		var path := members[index].scene_path
		ResourceLoader.load_threaded_request(path)
		while ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			await get_tree().process_frame
			if not is_inside_tree():
				return
		var scene := ResourceLoader.load_threaded_get(path) as PackedScene
		if scene == null:
			push_error("The character %s cannot be loaded." % path)
			continue
		var figure := scene.instantiate() as Node3D
		var studio := PortraitStudio.new()
		add_child(studio)
		portraits[index] = await studio.take(figure)
		studio.queue_free()
		if index != active:
			_rests[index] = _rests_of(figure.get_node(^"Skeleton3D") as Skeleton3D)
			_wardrobe[index] = _undress(figure)
			_is_ready[index] = true
		figure.free()


# --- Switching ----------------------------------------------------------------


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(ACTION) and not get_tree().paused:
		request_next()


## Asks for the next member who can stand.
func request_next() -> void:
	for step in range(1, members.size()):
		var index := (active + step) % members.size()
		if _is_ready[index]:
			_wanted = index
			_patience_left = PATIENCE
			return


func _physics_process(delta: float) -> void:
	if get_tree().paused:
		return
	_rest_left = maxf(_rest_left - delta, 0.0)
	_patience_left = maxf(_patience_left - delta, 0.0)
	for index in range(members.size()):
		if index != active:
			_health[index] = minf(_health[index] + HEALING * delta / _combat.damageable.maximum_health, 1.0)
	if _wanted >= 0 and can_switch():
		switch_to(_wanted)
	elif _patience_left <= 0.0:
		_wanted = -1


func can_switch() -> bool:
	return (
		_rest_left <= 0.0 and _combat.action == PlayerCombat.Action.FREE
		and _combat.body.is_physics_processing() and not _combat.body.is_busy() and _combat.damageable.is_alive()
	)


func switch_to(index: int) -> void:
	_wanted = -1
	if index == active or not _is_ready[index]:
		return
	_health[active] = health_of(active)
	_rests[active] = _rests_of(_skeleton)
	_wardrobe[active] = _undress(_character)
	_dress(index)
	_hand_over(index)
	active = index
	if _combat.body.is_on_floor() and _combat.body.wish_direction().length_squared() < 0.01:
		_combat.animator.settle(&"Arrive")
	_combat.damageable.health = _health[index] * _combat.damageable.maximum_health
	_rest_left = REST
	var effects := CombatEffects.of(self)
	var place := _combat.body.global_position
	BodyEffects.arrive(effects, place, EffectPalette.tone(&"sword"))
	effects.play_sound(&"switch", place + Vector3.UP, 0.0, SoundBank.Rank.PLAYER)
	switched.emit(index)


## Her weapons in the order of the arsenal. A lone member, who cannot switch, gets them all.
func weapons_of(index: int) -> Array[WeaponData]:
	var ids := members[index].weapon_ids
	var own: Array[WeaponData] = arsenal.filter(func(weapon: WeaponData) -> bool: return weapon.id in ids)
	return own if members.size() > 1 and not own.is_empty() else arsenal


## Whoever comes in for an armed member draws the weapon that she held last.
func _hand_over(index: int) -> void:
	var is_armed := _combat.weapon != null
	var lock := _combat.lock_target
	if is_armed:
		_held[active] = _combat.weapons.find(_combat.weapon)
	_combat.equip(-1)
	_combat.weapons = weapons_of(index)
	if is_armed:
		_combat.equip(_held[index])
		_combat.lock_target = lock


## Health of one member, 0 to 1.
func health_of(index: int) -> float:
	if index == active:
		return _combat.damageable.health / _combat.damageable.maximum_health
	return _health[index]


# --- What covers the bones ------------------------------------------------------


## Takes meshes, hair springs, cloth, and face from a character. Each part remembers whether
## it hung on the skeleton or on the character itself.
static func _undress(character: Node) -> Array:
	var skeleton := character.get_node(^"Skeleton3D")
	var worn: Array[Node] = []
	for part in skeleton.get_children():
		if part is MeshInstance3D or part is SpringBoneSimulator3D or part is CoatCloth:
			worn.append(part)
	for part in character.get_children():
		if part != skeleton and not part is AnimationPlayer:
			worn.append(part)
	for part in worn:
		part.set_meta(&"is_on_skeleton", part.get_parent() == skeleton)
		_disown(part)
		part.get_parent().remove_child(part)
	return worn


## The scene that a part came from no longer owns it.
static func _disown(node: Node) -> void:
	node.owner = null
	for child in node.get_children():
		_disown(child)


func _dress(index: int) -> void:
	for bone_name: String in _rests[index]:
		_skeleton.set_bone_rest(_skeleton.find_bone(bone_name), _rests[index][bone_name])
	for part: Node in _wardrobe[index]:
		if part.get_meta(&"is_on_skeleton"):
			_skeleton.add_child(part)
		else:
			_character.add_child(part)
	_wardrobe[index] = []


## Coats differ in cut, so their bones rest in other places.
static func _rests_of(skeleton: Skeleton3D) -> Dictionary:
	var rests := {}
	for bone in range(skeleton.get_bone_count()):
		var bone_name := skeleton.get_bone_name(bone)
		if bone_name.begins_with("Coat_"):
			rests[bone_name] = skeleton.get_bone_rest(bone)
	return rests
