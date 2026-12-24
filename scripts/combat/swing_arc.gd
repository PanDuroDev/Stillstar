class_name SwingArc
extends MeshInstance3D
## The great crescent that a strong blow draws. It follows the blade's real path, enlarged,
## so the picture and the cut always agree.

const SHADER := preload("res://resources/shaders/swing_arc.gdshader")
## Points along the crescent; the clip gives one pose per frame and the rest is curved in.
const STEPS := 48

var _material := ShaderMaterial.new()
var _sweep_time: float
var _fade_time: float
var _delay: float
var _clock: float = 0.0
## Stops the picture during a hit stop.
var is_held: Callable


## `grips` and `tips` are the blade's ends over the cut, in world space.
func _init(
	grips: PackedVector3Array, tips: PackedVector3Array, size: float, color: Color, accent: Color,
	sweep_time: float, fade_time: float, delay: float = 0.0, layer: int = 1
) -> void:
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sweep_time = maxf(sweep_time, 0.02)
	_fade_time = fade_time
	_delay = delay
	_material.shader = SHADER
	_material.render_priority = layer
	_material.set_shader_parameter(&"color", color)
	_material.set_shader_parameter(&"accent", accent)
	_material.set_shader_parameter(&"seed", randf() * 50.0)
	_material.set_shader_parameter(&"spread", size * 0.22)
	material_override = _material
	mesh = _build(grips, tips, size)
	extra_cull_margin = 4.0


static func curve_through(points: PackedVector3Array, at: float) -> Vector3:
	var last := points.size() - 1
	var index := clampi(int(at), 0, maxi(last - 1, 0))
	return points[index].cubic_interpolate(
		points[mini(index + 1, last)], points[maxi(index - 1, 0)], points[mini(index + 2, last)],
		at - index
	)


static func _build(grips: PackedVector3Array, tips: PackedVector3Array, size: float) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	for step in range(STEPS + 1):
		var part := float(step) / STEPS
		var at := part * (tips.size() - 1)
		var grip := curve_through(grips, at)
		var blade := curve_through(tips, at) - grip
		for side in range(2):
			vertices.append(grip + blade * size * (0.38 if side == 0 else 1.0))
			normals.append(blade.normalized())
			uvs.append(Vector2(part, side))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLE_STRIP, arrays)
	return result


func _process(delta: float) -> void:
	if is_held.is_valid() and is_held.call():
		return
	_clock += delta
	var time := _clock - _delay
	visible = time >= 0.0
	_material.set_shader_parameter(&"head", time / _sweep_time * 1.05)
	var fade := 1.0 - clampf((time - _sweep_time) / _fade_time, 0.0, 1.0)
	_material.set_shader_parameter(&"fade", fade)
	if fade <= 0.0:
		queue_free()
