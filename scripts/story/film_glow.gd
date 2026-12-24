class_name FilmGlow
extends MultiMeshInstance3D
## The lights of one FilmShot.Glow: soft discs that face the camera and go their way.

const TAIL := 16
const TAIL_TIME := 0.9
const SWAY := 0.35

var glow: FilmShot.Glow
var origin: Vector3

var _offsets: PackedVector3Array = []
var _delays: PackedFloat32Array = []


func _init(what: FilmShot.Glow, place: Vector3) -> void:
	glow = what
	origin = place
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3.ONE * -4000.0, Vector3.ONE * 8000.0)
	var chance := RandomNumberGenerator.new()
	chance.seed = what.count
	for _index in range(what.count):
		_offsets.append(Vector3(chance.randf_range(-0.5, 0.5), chance.randf_range(-0.5, 0.5), chance.randf_range(-0.5, 0.5)) * what.spread)
		_delays.append(chance.randf() * 0.35)
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = _disc()
	multimesh.instance_count = what.count * (TAIL if what.has_tail else 1)


static func _disc() -> QuadMesh:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.16, 0.34, 1.0])
	gradient.colors = PackedColorArray([Color.WHITE, Color.WHITE, Color(1, 1, 1, 0.3), Color(1, 1, 1, 0)])
	var picture := GradientTexture2D.new()
	picture.gradient = gradient
	picture.fill = GradientTexture2D.FILL_RADIAL
	picture.fill_from = Vector2(0.5, 0.5)
	picture.fill_to = Vector2(0.5, 0.0)
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	paint.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	paint.billboard_keep_scale = true
	paint.vertex_color_use_as_albedo = true
	paint.albedo_texture = picture
	paint.disable_fog = true
	var disc := QuadMesh.new()
	disc.material = paint
	return disc


## Where a light is at a moment of the shot, and how bright.
func place_at(index: int, time: float) -> Vector3:
	var share := clampf((time - glow.start) / glow.time - _delays[index] * float(glow.count > 1), 0.0, 1.0)
	var sway := Vector3(sin(time * 0.5 + index), 0.0, cos(time * 0.4 + index * 2.0)) * SWAY * float(glow.count > 1)
	return origin + glow.from.lerp(glow.to, share if glow.has_tail else smoothstep(0.0, 1.0, share)) + _offsets[index] + sway


func show_at(time: float) -> void:
	var is_on := time >= glow.start and (not glow.has_tail or time < glow.start + glow.time)
	visible = is_on
	if not is_on:
		return
	var rows := TAIL if glow.has_tail else 1
	for index in range(glow.count):
		for row in range(rows):
			var share := 1.0 - row / float(rows)
			var spot := place_at(index, maxf(time - row * TAIL_TIME / rows, glow.start))
			var flicker := 1.0 + 0.12 * sin(time * 6.0 + index * 1.7)
			multimesh.set_instance_transform(index * rows + row, Transform3D(Basis.from_scale(Vector3.ONE * glow.size * share * flicker), spot))
			multimesh.set_instance_color(index * rows + row, Color(glow.tone, minf((time - glow.start) * 1.5, 1.0) * share))
