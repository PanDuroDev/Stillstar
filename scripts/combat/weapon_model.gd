class_name WeaponModel
extends Node3D
## The visible weapon in the hand. It appears in a flash of light, and its magazine can
## leave the gun, fall, and come back in the other hand.

const TOON := preload("res://resources/shaders/weapon_toon.gdshader")
const OUTLINE := preload("res://resources/shaders/anime_outline.gdshader")
## Brightness by the material names in the model files.
const GLOWS := {"Design_matte": 0.0, "Design_metal": 0.12, "Design_glow": 1.4}
const APPEAR_TIME := 0.22

static var _materials: Dictionary[String, ShaderMaterial] = {}

var data: WeaponData
var _parts: Array[MeshInstance3D] = []
var _magazine: Node3D
var _seat: Transform3D
var _appear_left: float = APPEAR_TIME
var _flash: float = 0.0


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
	_apply_flash()


static func _material(role: String) -> ShaderMaterial:
	if not _materials.has(role):
		var material := ShaderMaterial.new()
		material.shader = TOON
		material.set_shader_parameter(&"glow", GLOWS.get(role, 0.0))
		if role != "Design_glow":
			var outline := ShaderMaterial.new()
			outline.shader = OUTLINE
			outline.set_shader_parameter(&"outline_color", Color(0.05, 0.03, 0.08))
			outline.set_shader_parameter(&"width_per_metre", 0.0007)
			material.next_pass = outline
		_materials[role] = material
	return _materials[role]


## Lights the whole weapon: 1 is white, 0 is its own colours.
func flash(amount: float) -> void:
	_flash = maxf(_flash, amount)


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


func _process(delta: float) -> void:
	_appear_left = maxf(_appear_left - delta, 0.0)
	_flash = move_toward(_flash, 0.0, delta * 6.0)
	_apply_flash()


func _apply_flash() -> void:
	var left := _appear_left / APPEAR_TIME
	scale = Vector3.ONE * lerpf(1.0, 0.4, left * left)
	var light := Color(data.trail_color.lightened(0.4), maxf(left, _flash))
	for part in _parts:
		part.set_instance_shader_parameter(&"flash", light)
