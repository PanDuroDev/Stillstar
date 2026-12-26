class_name SkyLand
extends Node3D
## What lives on a floating land: its pond and stream, the water that falls from its rim, its
## trees, and the lamp of the island that has one. The land itself is a model of
## tools/build_place_models.py, which also writes where these belong.
## Everything grows when the world loads; see GreatCrown.

const DATA := "res://resources/world/sky_lands.json"
const WATER := preload("res://resources/shaders/water.gdshader")
const FALL := preload("res://resources/shaders/sky_fall.gdshader")
const TREES: Array[String] = [
	"res://assets/vegetation/generated/tree_broadleaf_a_lod%d.res",
	"res://assets/vegetation/generated/tree_broadleaf_b_lod%d.res",
]
## Level of detail -> where it begins and ends, in metres.
const LEVELS := {1: Vector2(0.0, 200.0), 3: Vector2(200.0, 0.0)}
const GRAVITY := 9.8
## Speed of the stream at the rim, in metres per second.
const STREAM_SPEED := 2.4
const FALL_ROWS := 26
const FALL_SIDES := 20
const LAMP_COLOR := Color(1.0, 0.76, 0.42)
## A light seen as a star keeps this share of its distance as its size.
const STAR_SHARE := 0.022

static var _lands: Dictionary = {}

## Name of the model, and an entry of DATA.
@export var land: StringName
## How far the water falls before the air has taken it, in metres.
@export var drop: float = 46.0

var _clock: DayClock
var _star: MeshInstance3D
var _paint: StandardMaterial3D


func _ready() -> void:
	set_process(false)
	var plan := plan_of(land)
	if plan.is_empty():
		push_error("No floating land is called %s." % land)
		return
	_add_water(plan)
	_add_trees(plan["trees"])
	if not (plan["crown"] as Array).is_empty():
		_add_crown(plan["crown"])
	if not (plan["lamp"] as Array).is_empty():
		_add_lamp(plan["lamp"])


static func plan_of(title: StringName) -> Dictionary:
	if _lands.is_empty():
		_lands = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	return _lands.get(String(title), {})


## The lamp's place in the world, or infinity where there is none.
func lamp_point() -> Vector3:
	var lamp: Array = plan_of(land).get("lamp", [])
	return Vector3.INF if lamp.is_empty() else global_transform * Vector3(lamp[0], lamp[1], lamp[2])


func _add_water(plan: Dictionary) -> void:
	var still := ShaderMaterial.new()
	still.shader = WATER
	var pond := MeshInstance3D.new()
	pond.name = "Pond"
	pond.mesh = _pond_mesh(plan)
	pond.material_override = still
	pond.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pond.visibility_range_end = 400.0
	add_child(pond)

	var falling := ShaderMaterial.new()
	falling.shader = FALL
	var fall := MeshInstance3D.new()
	fall.name = "Fall"
	fall.mesh = _fall_mesh(plan)
	fall.material_override = falling
	fall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fall.extra_cull_margin = 6.0
	add_child(fall)
	add_child(_mist(plan))


func _pond_mesh(plan: Dictionary) -> ArrayMesh:
	const SIDES := 32
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_normal(Vector3.UP)
	tool.set_uv2(Vector2.ZERO)
	var pond: Array = plan["pond"]
	var middle := Vector3(pond[0], 0.0, pond[1])
	for side in range(SIDES):
		tool.add_vertex(middle)
		for step: int in [side, side + 1]:
			var angle := TAU * step / SIDES
			tool.add_vertex(middle + Vector3(cos(angle), 0.0, sin(angle)) * float(pond[2]))
	var stream: Array = plan["stream"]
	var reach := Vector3(0.0, 0.0, float(plan["half_width"]) * 1.3)
	for index in range(1, stream.size()):
		# A hair higher than the pond, so that the two do not flicker where they overlap.
		var from := Vector3(stream[index - 1][0], 0.01, stream[index - 1][1])
		var to := Vector3(stream[index][0], 0.01, stream[index][1])
		for corner: Vector3 in [from - reach, to - reach, to + reach, from - reach, to + reach, from + reach]:
			tool.add_vertex(corner)
	return tool.commit()


## A flat oval that starts as wide as the stream, thins out as it speeds up, and spreads again.
func _fall_mesh(plan: Dictionary) -> ArrayMesh:
	var lip: Array = plan["stream"][-1]
	var seconds := sqrt(2.0 * drop / GRAVITY)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row in range(FALL_ROWS + 1):
		var share := float(row) / FALL_ROWS
		var fallen := share * seconds
		var down := 0.5 * GRAVITY * fallen * fallen / drop
		var middle := Vector3(float(lip[0]) - 0.7 + STREAM_SPEED * fallen, -0.02 - down * drop, lip[1])
		var along := Vector3(STREAM_SPEED, -GRAVITY * fallen, 0.0).normalized()
		var outward := Vector3(-along.y, along.x, 0.0)
		var half_width := float(plan["half_width"]) * (1.0 + 0.9 * down)
		var half_depth := lerpf(0.12, 1.5, sqrt(down))
		for side in range(FALL_SIDES + 1):
			var angle := TAU * side / FALL_SIDES
			tool.set_normal((Vector3.BACK * cos(angle) / half_width + outward * sin(angle) / half_depth).normalized())
			tool.set_uv(Vector2(float(side) / FALL_SIDES * half_width * 4.2, 0.0))
			tool.set_uv2(Vector2(down, fallen))
			tool.add_vertex(middle + Vector3.BACK * cos(angle) * half_width + outward * sin(angle) * half_depth)
	for row in range(FALL_ROWS):
		for side in range(FALL_SIDES):
			var a := row * (FALL_SIDES + 1) + side
			var b := a + FALL_SIDES + 1
			for corner: int in [a, a + 1, b, a + 1, b + 1, b]:
				tool.add_index(corner)
	return tool.commit()


## Spray where the last strands break up.
func _mist(plan: Dictionary) -> GPUParticles3D:
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(2.0, drop * 0.22, 2.5)
	process.direction = Vector3.DOWN
	process.spread = 25.0
	process.initial_velocity_min = 1.5
	process.initial_velocity_max = 4.0
	process.gravity = Vector3(0.5, -0.8, 0.8)
	process.scale_min = 0.5
	process.scale_max = 1.3
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.3, 1.0])
	fade.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0.16), Color(1, 1, 1, 0)])
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	process.color_ramp = ramp
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 7.0
	quad.material = _puff(BaseMaterial3D.BILLBOARD_PARTICLES)
	(quad.material as StandardMaterial3D).vertex_color_use_as_albedo = true
	var mist := GPUParticles3D.new()
	mist.name = "Mist"
	mist.amount = 28
	mist.lifetime = 4.0
	mist.preprocess = 4.0
	mist.process_material = process
	mist.draw_pass_1 = quad
	mist.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mist.position = Vector3(float(plan["stream"][-1][0]) + STREAM_SPEED * 2.3, -drop * 0.72, 0.0)
	mist.visibility_aabb = AABB(Vector3(-15.0, -drop * 0.7, -15.0), Vector3(30.0, drop * 1.2, 30.0))
	mist.visibility_range_end = 450.0
	return mist


func _puff(billboard: BaseMaterial3D.BillboardMode) -> StandardMaterial3D:
	var disc := GradientTexture2D.new()
	disc.fill = GradientTexture2D.FILL_RADIAL
	disc.fill_from = Vector2(0.5, 0.5)
	disc.fill_to = Vector2(0.5, 0.0)
	disc.gradient = Gradient.new()
	disc.gradient.offsets = PackedFloat32Array([0.0, 0.12, 0.3, 1.0])
	disc.gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.9), Color(1, 1, 1, 0.3), Color(1, 1, 1, 0)])
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.billboard_mode = billboard
	paint.albedo_texture = disc
	return paint


func _add_trees(spots: Array) -> void:
	for kind in range(TREES.size()):
		var places: Array[Transform3D] = []
		for index in range(kind, spots.size(), TREES.size()):
			var spot: Array = spots[index]
			places.append(Transform3D(Basis(Vector3.UP, index * 2.4).scaled(Vector3.ONE * float(spot[3])), Vector3(spot[0], spot[1], spot[2])))
		if places.is_empty():
			continue
		for level: int in LEVELS:
			var trees := MultiMesh.new()
			trees.transform_format = MultiMesh.TRANSFORM_3D
			trees.mesh = _steady(load(TREES[kind] % level))
			trees.instance_count = places.size()
			for index in range(places.size()):
				trees.set_instance_transform(index, places[index])
			var grown := MultiMeshInstance3D.new()
			grown.multimesh = trees
			grown.visibility_range_begin = LEVELS[level].x
			grown.visibility_range_end = LEVELS[level].y
			add_child(grown)


## The same tree with leaves that do not grow with distance; see GreatCrown.
func _steady(tree: Mesh) -> Mesh:
	var own := tree.duplicate() as Mesh
	for surface in range(own.get_surface_count()):
		var paint := own.surface_get_material(surface) as ShaderMaterial
		if paint != null and paint.get_shader_parameter("season_kind") != null:
			own.surface_set_material(surface, GreatCrown.steady(paint))
	return own


## The young tree at the top blossoms like the World Tree, whose roots it grows from.
func _add_crown(crown: Array) -> void:
	var blossom := GreatCrown.new()
	blossom.name = "Crown"
	blossom.position = Vector3(crown[0], 0.0, crown[2])
	blossom.height = crown[1]
	blossom.reach = crown[3]
	blossom.count = 12
	blossom.size = float(crown[3]) * 0.3
	blossom.number = hash(land) % 97
	blossom.is_pink = true
	add_child(blossom)


## A lamp that somebody lights every night. From the ground it looks like a low star.
func _add_lamp(lamp: Array) -> void:
	var light := NightLamp.new()
	light.name = "Lamp"
	light.position = Vector3(lamp[0], lamp[1], lamp[2])
	light.light_color = LAMP_COLOR
	light.omni_range = 16.0
	light.shadow_enabled = false
	light.distance_fade_enabled = true
	light.distance_fade_begin = 200.0
	light.distance_fade_length = 60.0
	add_child(light)
	_paint = _puff(BaseMaterial3D.BILLBOARD_ENABLED)
	_paint.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_paint.billboard_keep_scale = true
	_paint.disable_fog = true
	_star = MeshInstance3D.new()
	_star.name = "Star"
	_star.mesh = QuadMesh.new()
	_star.material_override = _paint
	_star.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_star.position = light.position
	add_child(_star)
	_clock = get_tree().root.find_child("DayClock", true, false) as DayClock
	set_process(_clock != null)
	_star.visible = false


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	var night := NightLamp.darkness(_clock.hour)
	_star.visible = camera != null and night > 0.02
	if not _star.visible:
		return
	var away := camera.global_position.distance_to(_star.global_position)
	_star.scale = Vector3.ONE * maxf(away * STAR_SHARE, 1.6)
	_paint.albedo_color = Color(LAMP_COLOR, night * (0.9 + 0.1 * sin(Time.get_ticks_msec() * 0.0017)))
