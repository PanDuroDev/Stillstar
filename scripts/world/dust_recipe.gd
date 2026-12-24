class_name DustRecipe
extends RefCounted
## How one kind of ground answers a foot, a blade, or a bullet: a cloud of drawn puffs and a
## few solid bits. The kinds differ in shape and movement, not only in colour.

const PUFF := preload("res://resources/shaders/dust_puff.gdshader")

var puff_color := Color.WHITE
## The darker of the puff's two flat tones, as a share of its colour.
var puff_shade := Color(0.86, 0.86, 0.88)
## Width and height of a puff; low and wide clouds hug the ground.
var puff_stretch := Vector2.ONE
var puff_opacity: float = 0.85
var puff_count: float = 1.0
var puff_size: float = 1.0
var puff_speed: float = 1.0
var puff_life: float = 0.6
## A steady push: lift, or the wind.
var puff_drift := Vector3(0.0, 0.5, 0.0)
## 0 throws the cloud up the surface's normal, 1 rolls it along the ground.
var puff_flatness: float = 0.0

var bit_mesh: Mesh
var bit_colors: Gradient
var bit_count: float = 1.0
var bit_size: float = 1.0
var bit_speed: float = 1.0
var bit_life: float = 0.7
var bit_drift := Vector3(0.0, -9.8, 0.0)
var bit_damping: float = 0.0
var bit_spread: float = 55.0

var puff_material: ShaderMaterial


static func all() -> Array[DustRecipe]:
	var recipes: Array[DustRecipe] = []
	for kind: GroundKind.Kind in GroundKind.Kind.values():
		var recipe := _make(kind)
		recipe.puff_material = _puff(recipe.puff_shade, recipe.puff_stretch, recipe.puff_opacity, 1.0)
		recipes.append(recipe)
	return recipes


static func _make(kind: GroundKind.Kind) -> DustRecipe:
	var recipe := DustRecipe.new()
	match kind:
		GroundKind.Kind.GRASS:
			# Little dust; blades leap up and flutter back.
			recipe.puff_color = Color(0.86, 0.88, 0.66)
			recipe.puff_shade = Color(0.82, 0.88, 0.76)
			recipe.puff_opacity = 0.5
			recipe.puff_count = 0.5
			recipe.puff_size = 0.8
			recipe.bit_mesh = _blade()
			recipe.bit_colors = _tones([Color(0.3, 0.56, 0.18), Color(0.62, 0.82, 0.3), Color(0.9, 0.9, 0.46)])
			recipe.bit_count = 1.8
			recipe.bit_size = 1.25
			recipe.bit_speed = 0.95
			recipe.bit_life = 1.3
			recipe.bit_drift = Vector3(0.5, -3.2, 0.3)
			recipe.bit_damping = 2.2
		GroundKind.Kind.SOIL:
			recipe.puff_color = Color(0.74, 0.57, 0.39)
			recipe.puff_shade = Color(0.84, 0.8, 0.78)
			recipe.puff_life = 0.75
			recipe.bit_mesh = _crumb(Vector3(0.05, 0.045, 0.05))
			recipe.bit_colors = _tones([Color(0.45, 0.31, 0.2), Color(0.62, 0.45, 0.3)])
			recipe.bit_count = 0.8
		GroundKind.Kind.ROCK:
			# Hard ground gives thin dust and quick chips.
			recipe.puff_color = Color(0.77, 0.77, 0.78)
			recipe.puff_opacity = 0.7
			recipe.puff_count = 0.7
			recipe.puff_size = 0.75
			recipe.puff_life = 0.5
			recipe.bit_mesh = _crumb(Vector3(0.07, 0.05, 0.06))
			recipe.bit_colors = _tones([Color(0.4, 0.42, 0.5), Color(0.68, 0.69, 0.73)])
			recipe.bit_speed = 1.25
		GroundKind.Kind.SNOW:
			# Powder rises softly, and its flakes hang in the air.
			recipe.puff_color = Color(0.95, 0.98, 1.0)
			recipe.puff_shade = Color(0.84, 0.92, 1.0)
			recipe.puff_opacity = 0.8
			recipe.puff_count = 1.1
			recipe.puff_size = 1.15
			recipe.puff_speed = 0.8
			recipe.puff_life = 1.15
			recipe.puff_drift = Vector3(0.15, 0.35, 0.05)
			recipe.bit_mesh = _dot(0.055, Vector2.ONE, Color(0.86, 0.94, 1.0))
			recipe.bit_colors = _tones([Color(0.9, 0.96, 1.0), Color.WHITE])
			recipe.bit_count = 2.4
			recipe.bit_speed = 1.1
			recipe.bit_life = 1.9
			recipe.bit_drift = Vector3(0.2, -0.45, 0.08)
			recipe.bit_damping = 4.5
			recipe.bit_spread = 70.0
		GroundKind.Kind.SAND:
			# Low sheets that the wind carries off, with grains streaming ahead.
			recipe.puff_color = Color(1.0, 0.9, 0.67)
			recipe.puff_shade = Color(0.92, 0.85, 0.76)
			recipe.puff_stretch = Vector2(1.5, 0.62)
			recipe.puff_count = 1.1
			recipe.puff_size = 1.05
			recipe.puff_speed = 0.9
			recipe.puff_life = 1.0
			recipe.puff_drift = Vector3(2.2, 0.15, 1.6)
			recipe.puff_flatness = 0.75
			recipe.bit_mesh = _dot(0.035, Vector2(2.4, 0.7), Color(0.9, 0.8, 0.7))
			recipe.bit_colors = _tones([Color(0.86, 0.66, 0.38), Color(1.0, 0.88, 0.62)])
			recipe.bit_count = 2.2
			recipe.bit_speed = 0.9
			recipe.bit_life = 0.9
			recipe.bit_drift = Vector3(3.2, -3.0, 2.4)
			recipe.bit_damping = 1.0
			recipe.bit_spread = 65.0
		GroundKind.Kind.RED_ROCK:
			recipe.puff_color = Color(0.88, 0.54, 0.38)
			recipe.puff_shade = Color(0.85, 0.76, 0.76)
			recipe.puff_life = 0.8
			recipe.puff_drift = Vector3(0.9, 0.9, 0.7)
			recipe.bit_mesh = _crumb(Vector3(0.08, 0.04, 0.06))
			recipe.bit_colors = _tones([Color(0.5, 0.24, 0.18), Color(0.84, 0.55, 0.38)])
			recipe.bit_speed = 1.15
		GroundKind.Kind.CONCRETE:
			# Fine cement billows and lingers while grit rattles down.
			recipe.puff_color = Color(0.76, 0.75, 0.73)
			recipe.puff_shade = Color(0.84, 0.85, 0.89)
			recipe.puff_opacity = 0.75
			recipe.puff_size = 1.2
			recipe.puff_speed = 0.85
			recipe.puff_life = 1.25
			recipe.puff_drift = Vector3(0.1, 0.7, 0.05)
			recipe.bit_mesh = _crumb(Vector3(0.045, 0.045, 0.045))
			recipe.bit_colors = _tones([Color(0.35, 0.35, 0.37), Color(0.72, 0.71, 0.69)])
			recipe.bit_count = 1.7
			recipe.bit_size = 0.85
			recipe.bit_speed = 1.2
	return recipe


static func _puff(shade: Color, stretch: Vector2, opacity: float, lumps: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = PUFF
	material.set_shader_parameter(&"shade", shade)
	material.set_shader_parameter(&"stretch", stretch)
	material.set_shader_parameter(&"opacity", opacity)
	material.set_shader_parameter(&"lumps", lumps)
	return material


## A picture that always faces the view: a flake or a grain.
static func _dot(size: float, stretch: Vector2, shade: Color) -> Mesh:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * size
	quad.material = _puff(shade, stretch, 1.0, 0.0)
	return quad


static func solid_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material


static func _crumb(size: Vector3) -> Mesh:
	var crumb := PrismMesh.new()
	crumb.size = size
	crumb.left_to_right = 0.3
	crumb.material = solid_material()
	return crumb


## A folded blade of grass, pointed at both ends.
static func _blade() -> Mesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var points := [
		Vector3(0.0, -0.11, 0.0), Vector3(0.02, 0.0, 0.02), Vector3(0.0, 0.11, 0.0),
		Vector3(0.0, -0.11, 0.0), Vector3(0.0, 0.11, 0.0), Vector3(-0.02, 0.0, 0.02),
	]
	for point: Vector3 in points:
		tool.set_normal(Vector3.BACK)
		tool.add_vertex(point)
	tool.set_material(solid_material())
	return tool.commit()


static func _tones(colors: Array[Color]) -> Gradient:
	var gradient := Gradient.new()
	var offsets := PackedFloat32Array()
	for index in range(colors.size()):
		offsets.append(float(index) / maxf(colors.size() - 1, 1.0))
	gradient.offsets = offsets
	gradient.colors = PackedColorArray(colors)
	return gradient
