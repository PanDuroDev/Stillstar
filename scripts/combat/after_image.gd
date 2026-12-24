class_name AfterImage
extends Node3D
## Copies of the character's pose that stay behind and fade. Each copy is a second skeleton
## that shares the character's meshes, so a copy costs only a set of bone poses.

const SHADER := preload("res://resources/shaders/after_image.gdshader")
const COPIES := 8

var _source: Skeleton3D
var _copies: Array[Skeleton3D] = []
var _materials: Array[ShaderMaterial] = []
var _left := PackedFloat32Array()
var _seconds := PackedFloat32Array()
var _next: int = 0
var _wanted_tone: EffectTone
var _wanted_seconds: float = 0.0


func _init(source: Skeleton3D) -> void:
	_source = source
	top_level = true


func _ready() -> void:
	for _index in range(COPIES):
		var material := ShaderMaterial.new()
		material.shader = SHADER
		material.set_shader_parameter(&"wear_map", EffectStage.WEAR)
		var copy := Skeleton3D.new()
		for bone in range(_source.get_bone_count()):
			copy.add_bone(_source.get_bone_name(bone))
			copy.set_bone_parent(bone, _source.get_bone_parent(bone))
			copy.set_bone_rest(bone, _source.get_bone_rest(bone))
		copy.top_level = true
		copy.visible = false
		add_child(copy)
		for part: Node in _source.get_children():
			if not part is MeshInstance3D:
				continue
			var body := MeshInstance3D.new()
			body.mesh = (part as MeshInstance3D).mesh
			body.skin = (part as MeshInstance3D).skin
			body.material_override = material
			body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			copy.add_child(body)
			body.skeleton = ^".."
		_copies.append(copy)
		_materials.append(material)
		_left.append(0.0)
		_seconds.append(1.0)
	# The pose with the weapon arms laid over it exists only in this signal.
	_source.skeleton_updated.connect(_capture)


## Leaves a copy at the next drawn pose.
func leave(tone: EffectTone, seconds: float) -> void:
	_wanted_tone = tone
	_wanted_seconds = seconds


func _capture() -> void:
	if _wanted_seconds <= 0.0:
		return
	var copy := _copies[_next]
	_match_body(copy)
	copy.global_transform = _source.global_transform
	for bone in range(_source.get_bone_count()):
		copy.set_bone_pose(bone, _source.get_bone_pose(bone))
	_materials[_next].set_shader_parameter(&"base", _wanted_tone.base)
	_materials[_next].set_shader_parameter(&"core", _wanted_tone.core)
	_left[_next] = _wanted_seconds
	_seconds[_next] = _wanted_seconds
	_wanted_seconds = 0.0
	_next = (_next + 1) % COPIES


## The player can switch to a character with other clothes.
func _match_body(copy: Skeleton3D) -> void:
	var index := 0
	for part: Node in _source.get_children():
		if part is MeshInstance3D and index < copy.get_child_count():
			var body := copy.get_child(index) as MeshInstance3D
			body.mesh = (part as MeshInstance3D).mesh
			body.skin = (part as MeshInstance3D).skin
			index += 1


func _process(delta: float) -> void:
	for index in range(COPIES):
		_left[index] = maxf(_left[index] - delta, 0.0)
		_copies[index].visible = _left[index] > 0.0
		_materials[index].set_shader_parameter(&"fade", _left[index] / _seconds[index])
