class_name GreatCrown
extends Node3D
## The crown of a giant tree: the crowns of ordinary trees, much enlarged, on a dome over its
## limbs. It grows when the world loads, because a scene saved without a display loses the
## contents of a MultiMesh.

const MESH := "res://assets/vegetation/generated/tree_broadleaf_a_lod%d.res"
## Level of detail -> where it begins and ends, in metres.
const LEVELS := {1: Vector2(0.0, 230.0), 3: Vector2(230.0, 0.0)}
const PINK_DARK := Color("b85a8c")
const PINK_LIGHT := Color("ffd3e4")

## Middle of the dome above the foot of the tree, and its radius.
@export var height: float = 20.0
@export var reach: float = 9.0
@export var count: int = 14
@export var size: float = 2.4
@export var is_pink: bool = false
@export var number: int = 0


func _ready() -> void:
	var spots := places()
	for level: int in LEVELS:
		var crowns := MultiMesh.new()
		crowns.transform_format = MultiMesh.TRANSFORM_3D
		crowns.mesh = _mesh(level)
		crowns.instance_count = spots.size()
		for index in range(spots.size()):
			crowns.set_instance_transform(index, spots[index])
		var crown := MultiMeshInstance3D.new()
		crown.multimesh = crowns
		crown.visibility_range_begin = LEVELS[level].x
		crown.visibility_range_end = LEVELS[level].y
		add_child(crown)


func places() -> Array[Transform3D]:
	var rng := RandomNumberGenerator.new()
	rng.seed = number * 31 + 7
	var spots: Array[Transform3D] = []
	for index in range(count):
		var rise := lerpf(-0.3, 1.0, (index + 0.5) / count)
		var out := sqrt(maxf(1.0 - rise * rise, 0.0)) * reach * rng.randf_range(0.7, 1.05)
		var angle := index * 2.39996
		var scale_now := size * rng.randf_range(0.8, 1.15)
		# An ordinary tree carries its crown about 3.2 m above its foot.
		spots.append(Transform3D(
			Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * scale_now),
			Vector3(cos(angle) * out, height + rise * reach * 0.62 - scale_now * 3.2, sin(angle) * out)
		))
	return spots


## The leaves alone, without the small trunk of the ordinary tree.
func _mesh(level: int) -> Mesh:
	var mesh := load(MESH % level) as ArrayMesh
	var leaves := ArrayMesh.new()
	for surface in range(mesh.get_surface_count()):
		var paint := mesh.surface_get_material(surface) as ShaderMaterial
		if paint == null or paint.get_shader_parameter("season_kind") != 1:
			continue
		paint = steady(paint)
		if is_pink:
			paint.set_shader_parameter("palette_dark", PINK_DARK)
			paint.set_shader_parameter("palette_light", PINK_LIGHT)
			paint.set_shader_parameter("district_share", 0.0)
		leaves.add_surface_from_arrays(
			Mesh.PRIMITIVE_TRIANGLES, mesh.surface_get_arrays(surface), [], {}, mesh.surface_get_format(surface) & ~Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES
		)
		leaves.surface_set_material(leaves.get_surface_count() - 1, paint)
	leaves.custom_aabb = mesh.custom_aabb
	return leaves


## The paint of an ordinary tree for one that changes its level of detail elsewhere. Its dabs
## would otherwise grow at the distances of the ordinary tree.
static func steady(paint: ShaderMaterial) -> ShaderMaterial:
	var own := paint.duplicate() as ShaderMaterial
	own.set_shader_parameter("blends_levels", false)
	return own
