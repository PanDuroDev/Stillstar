class_name SlashTrail
extends MeshInstance3D
## The bright sheet a blade leaves behind it.

const LIFETIME := 0.16
const FADE_TIME := 0.14
## Points drawn between two blade positions, so a fast cut stays round.
const SMOOTHING := 6
const SHADER := preload("res://resources/shaders/slash_trail.gdshader")

var _inner := PackedVector3Array()
var _outer := PackedVector3Array()
var _born := PackedFloat32Array()
var _clock: float = 0.0
var _closing: float = 0.0
var _is_closed: bool = false


func _init(color: Color) -> void:
	top_level = true
	mesh = ImmediateMesh.new()
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 8.0
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter(&"color", color)
	material_override = material


## Both ends of the blade in world space, `age` seconds before now.
func add_blade(inner: Vector3, outer: Vector3, age: float = 0.0) -> void:
	_inner.append(inner)
	_outer.append(outer)
	_born.append(_clock - age)


func close() -> void:
	_is_closed = true


## `pace` is 0 while a hit stop holds the picture.
func advance(delta: float, pace: float = 1.0) -> void:
	_clock += delta * pace
	if _is_closed:
		_closing += delta * pace
		if _closing >= FADE_TIME:
			queue_free()
			return
	while not _born.is_empty() and _clock - _born[0] > LIFETIME:
		_inner.remove_at(0)
		_outer.remove_at(0)
		_born.remove_at(0)


func _process(delta: float) -> void:
	if _is_closed:
		advance(delta)
	_redraw()


func _redraw() -> void:
	var sheet := mesh as ImmediateMesh
	sheet.clear_surfaces()
	if _born.size() < 2:
		return
	(material_override as ShaderMaterial).set_shader_parameter(
		&"strength", 1.0 - _closing / FADE_TIME
	)
	sheet.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for step in range((_born.size() - 1) * SMOOTHING + 1):
		var at := float(step) / SMOOTHING
		var index := mini(int(at), _born.size() - 2)
		var born := lerpf(_born[index], _born[index + 1], at - index)
		var newness := clampf(1.0 - (_clock - born) / LIFETIME, 0.0, 1.0)
		sheet.surface_set_uv(Vector2(newness, 0.0))
		sheet.surface_add_vertex(SwingArc.curve_through(_inner, at))
		sheet.surface_set_uv(Vector2(newness, 1.0))
		sheet.surface_add_vertex(SwingArc.curve_through(_outer, at))
	sheet.surface_end()
