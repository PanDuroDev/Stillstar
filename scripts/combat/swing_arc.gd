class_name SwingArc
extends MeshInstance3D
## The great crescent that a strong blow draws. It follows the blade's real path, enlarged,
## so the picture and the cut always agree. EffectStage keeps a few and uses them again.

## Points along the crescent; the clip gives one pose per frame and the rest is curved in.
const STEPS := 40
## The hollow of the crescent, as a share of the blade's length from the grip.
const HOLLOW := 0.42

## Stops the picture during a hit stop.
var is_held: Callable
var is_busy: bool = false

var _sweep_time: float
var _fade_time: float
var _spread: float
var _thickness: float
var _clock: float = 0.0
var _sheet := ArrayMesh.new()


func _init() -> void:
	top_level = true
	visible = false
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 4.0
	mesh = _sheet


## `grips` and `tips` are the blade's ends over the cut, in world space.
func begin(
	grips: PackedVector3Array, tips: PackedVector3Array, size: float, tone: EffectTone,
	sweep_time: float, fade_time: float, thickness: float, layer: int
) -> void:
	_sweep_time = maxf(sweep_time, 0.02)
	_fade_time = fade_time
	_thickness = thickness
	_spread = size * 0.12
	_clock = 0.0
	is_busy = true
	material_override = EffectStage.arc_material(layer)
	tone.give(self)
	set_instance_shader_parameter(&"play", Vector4(0.0, randf() * 20.0, 0.0, 0.0))
	_build(grips, tips, size)
	global_transform = Transform3D.IDENTITY
	_show()


static func curve_through(points: PackedVector3Array, at: float) -> Vector3:
	var last := points.size() - 1
	var index := clampi(int(at), 0, maxi(last - 1, 0))
	return points[index].cubic_interpolate(
		points[mini(index + 1, last)], points[maxi(index - 1, 0)], points[mini(index + 2, last)],
		at - index
	)


func _build(grips: PackedVector3Array, tips: PackedVector3Array, size: float) -> void:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	for step in range(STEPS + 1):
		var part := float(step) / STEPS
		var at := part * (tips.size() - 1)
		var grip := curve_through(grips, at)
		var blade := curve_through(tips, at) - grip
		for side in range(2):
			vertices.append(grip + blade * size * (HOLLOW if side == 0 else 1.0))
			normals.append(blade.normalized())
			uvs.append(Vector2(part, side))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	_sheet.clear_surfaces()
	_sheet.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLE_STRIP, arrays)


func _process(delta: float) -> void:
	if not is_busy or (is_held.is_valid() and is_held.call()):
		return
	_clock += delta
	_show()


func _show() -> void:
	var left := 1.0 - clampf((_clock - _sweep_time) / _fade_time, 0.0, 1.0)
	set_instance_shader_parameter(&"sweep", Vector4(_clock / _sweep_time * 1.05, left, _spread, _thickness))
	is_busy = left > 0.0
	visible = is_busy
