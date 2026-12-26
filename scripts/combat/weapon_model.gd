class_name WeaponModel
extends Node3D
## The visible weapon in the hand. It forms tile by tile from the grip outwards and breaks up
## again when it is put away. Its magazine can leave the gun, fall, and come back in the
## other hand.

const TOON := preload("res://resources/shaders/weapon_toon.gdshader")
const OUTLINE := preload("res://resources/shaders/weapon_outline.gdshader")
## Brightness by the material names in the model files.
const GLOWS := {"Design_matte": 0.0, "Design_metal": 0.12, "Design_glow": 1.4}
const APPEAR_TIME := 0.26
const LEAVE_TIME := 0.24
const SHARD_GAP := 0.025
## Tiles at the edge are missing up to this far behind it.
const EDGE := 0.3
const BREECH_TRAVEL := 0.05
const BREECH_BACK := 0.05
const BREECH_WAIT := 0.4
const BREECH_FORWARD := 0.12

static var _materials: Dictionary[String, ShaderMaterial] = {}

var data: WeaponData
var _parts: Array[MeshInstance3D] = []
var _magazine: Node3D
var _seat: Transform3D
## A part that every shot throws back, with the light of the shot in it.
var _breech: Node3D
var _breech_seat: Vector3
var _since_shot: float = 100.0
var _appear_left: float = APPEAR_TIME
var _flash: float = 0.0
var _leave_left: float = 0.0
var _shard_left: float = 0.0
## The far end of the weapon, measured from the grip.
var _tip: Vector3


func _init(weapon: WeaponData) -> void:
	data = weapon
	name = "WeaponModel"


func _ready() -> void:
	var model := data.model.instantiate() as Node3D
	add_child(model)
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		_parts.append(part)
		for surface in range(part.mesh.get_surface_count()):
			var source := part.mesh.surface_get_material(surface)
			part.set_surface_override_material(surface, _material(source.resource_name))
		if part.name.begins_with("magazine"):
			_magazine = part
			_seat = part.transform
		elif part.name.begins_with("breech"):
			_breech = part
			_breech_seat = part.position
	_tip = data.muzzle if data.is_gun() else Vector3(0.0, data.blade_end, 0.0)
	_apply_look()
	_greet.call_deferred()


static func _material(role: String) -> ShaderMaterial:
	if not _materials.has(role):
		var material := ShaderMaterial.new()
		material.shader = TOON
		material.set_shader_parameter(&"glow", GLOWS.get(role, 0.0))
		if role != "Design_glow":
			var outline := ShaderMaterial.new()
			outline.shader = OUTLINE
			material.next_pass = outline
		_materials[role] = material
	return _materials[role]


## Lights the whole weapon: 1 is white, 0 is its own colours.
func flash(amount: float) -> void:
	_flash = maxf(_flash, amount)


## The gun has fired; a breech goes back at once, waits, and closes again.
func cycle() -> void:
	_since_shot = 0.0


## How far the breech is open, 0 to 1, this long after a shot.
static func breech_open(since: float) -> float:
	return smoothstep(0.0, BREECH_BACK, since) * (1.0 - smoothstep(BREECH_WAIT, BREECH_WAIT + BREECH_FORWARD, since))


func muzzle_position() -> Vector3:
	return global_transform * data.muzzle


func magazine() -> Node3D:
	return _magazine


func set_magazine_visible(is_shown: bool) -> void:
	if _magazine != null:
		_magazine.visible = is_shown


## Moves the magazine with a hand; the seat is restored when it goes back in.
func place_magazine(place: Transform3D) -> void:
	if _magazine != null:
		# On its own the magazine no longer swings with the gun.
		_magazine.top_level = true
		_magazine.global_transform = place


func seat_magazine() -> void:
	if _magazine != null:
		_magazine.top_level = false
		_magazine.transform = _seat
		_magazine.visible = true


## Where the magazine sits, measured from the grip.
func magazine_seat() -> Transform3D:
	return _seat


func is_leaving() -> bool:
	return _leave_left > 0.0


## Lets go of the hand and breaks up from the tip back to the grip, where it is in the world
## or on the bone where it hangs.
func leave(hanger: Node3D = null) -> void:
	seat_magazine()
	_leave_left = LEAVE_TIME
	reparent(hanger if hanger != null else CombatEffects.of(self))


func _greet() -> void:
	if is_inside_tree():
		var effects := CombatEffects.of(self)
		effects.stage.shape(EffectStage.Shape.RING, global_position, data.tone(), 0.7, 0.2, randf() * TAU, 0.6)


func _process(delta: float) -> void:
	_flash = move_toward(_flash, 0.0, delta * 6.0)
	if _breech != null:
		_since_shot += delta
		_breech.position = _breech_seat + Vector3.DOWN * BREECH_TRAVEL * breech_open(_since_shot)
	if is_leaving():
		_leave_left -= delta
		if _leave_left <= 0.0:
			queue_free()
			return
	elif _appear_left > 0.0:
		_appear_left = maxf(_appear_left - delta, 0.0)
		if _appear_left <= 0.0:
			_gleam()
	_shed(delta)
	_apply_look()


## 0 while nothing of the weapon exists, 1 when it is whole.
func _wholeness() -> float:
	if is_leaving():
		return _leave_left / LEAVE_TIME
	return 1.0 - _appear_left / APPEAR_TIME


## Small tiles of light fly from the edge where the weapon forms or breaks up.
func _shed(delta: float) -> void:
	var whole := _wholeness()
	_shard_left -= delta
	if whole >= 1.0 or _shard_left > 0.0:
		return
	_shard_left = SHARD_GAP
	var edge := global_transform * (_tip * whole)
	var outwards := (global_basis * _tip).normalized()
	var away := Vector3.UP if is_leaving() else -outwards
	CombatEffects.of(self).stage.shards(EffectStage.Piece.TILE, edge, away, data.tone(), 4, 1.4, 0.075, 0.45, 0.8, -0.8)


## The finished weapon catches the light once, at its tip.
func _gleam() -> void:
	var effects := CombatEffects.of(self)
	var tip := global_transform * _tip
	effects.stage.shape(EffectStage.Shape.GLINT, tip, data.tone(), 0.6, 0.16)
	effects.stage.cut(global_position.lerp(tip, 0.55), tip - global_position, data.tone(), _tip.length() * 1.3, 0.14)


func _apply_look() -> void:
	var whole := _wholeness()
	var reach := (_tip.length() + EDGE) * whole if whole < 1.0 else 1e5
	var grip := global_position if is_inside_tree() else Vector3.ZERO
	var light := Color(data.tone().core, _flash)
	for part in _parts:
		part.set_instance_shader_parameter(&"flash", light)
		part.set_instance_shader_parameter(&"formed", Vector4(grip.x, grip.y, grip.z, reach))
