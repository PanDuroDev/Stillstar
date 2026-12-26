class_name SlashTrail
extends MeshInstance3D
## The bright sheet a blade leaves behind it.

const LIFETIME := 0.16
const FADE_TIME := 0.14
## Points drawn between two blade positions, so a fast cut stays round.
const SMOOTHING := 6
## The sheet is never narrower than this across its way, or the cut of a small or slanted blade
## would be a thread that nobody sees.
const LEAST_WIDTH := 0.42

var _inner := PackedVector3Array()
var _outer := PackedVector3Array()
var _born := PackedFloat32Array()
var _clock: float = 0.0
var _closing: float = 0.0
var _is_closed: bool = false
var _seed: float = randf() * 20.0


func _init(tone: EffectTone) -> void:
	top_level = true
	mesh = ImmediateMesh.new()
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 8.0
	material_override = EffectStage.trail_material()
	tone.give(self)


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
	set_instance_shader_parameter(&"play", Vector4(1.0 - _closing / FADE_TIME, _seed, 0.0, 0.0))
	var middle := Vector3.ZERO
	for point in _inner:
		middle += point / _inner.size()
	sheet.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for step in range((_born.size() - 1) * SMOOTHING + 1):
		var at := float(step) / SMOOTHING
		var index := mini(int(at), _born.size() - 2)
		var born := lerpf(_born[index], _born[index + 1], at - index)
		var newness := clampf(1.0 - (_clock - born) / LIFETIME, 0.0, 1.0)
		var outer := SwingArc.curve_through(_outer, at)
		# Pointed at the old end, and slender at the blade.
		var least := LEAST_WIDTH * minf(minf(newness * 2.5, (1.0 - newness) * 5.0 + 0.2), 1.0)
		var inner := widened(SwingArc.curve_through(_inner, at), outer, _outer[index + 1] - _outer[index], middle, least)
		sheet.surface_set_uv(Vector2(newness, 0.0))
		sheet.surface_add_vertex(inner)
		sheet.surface_set_uv(Vector2(newness, 1.0))
		sheet.surface_add_vertex(outer)
	sheet.surface_end()


## The inner end of the blade, moved towards the middle of the swing if the sheet is too narrow.
static func widened(inner: Vector3, outer: Vector3, way: Vector3, middle: Vector3, least: float) -> Vector3:
	var along := way.normalized()
	var width := (inner - outer).slide(along).length() if along.is_normalized() else inner.distance_to(outer)
	if width >= least or not along.is_normalized():
		return inner
	var across := (middle - outer).slide(along)
	if across.length() < 0.05:
		across = along.cross(Vector3.UP)
	return inner + across.normalized() * (least - width)
