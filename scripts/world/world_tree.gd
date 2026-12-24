class_name WorldTree
extends Node3D
## The leaves of the World Tree, and the petals around it. They rise instead of falling, as the
## people did whom it lifted off the roads. The wood is a model of tools/build_place_models.py,
## which also writes where the crowns belong.

const DATA := "res://resources/world/world_tree.json"
## Size of a tuft of leaves; smaller ones look like leaves, larger ones like paper.
const TUFT := 3.4
const PETAL_COLOR := Color(1.0, 0.74, 0.86)


func _ready() -> void:
	var plan: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	for index in range((plan["crowns"] as Array).size()):
		var spot: Array = plan["crowns"][index]
		var crown := GreatCrown.new()
		crown.name = "Crown%d" % index
		crown.position = Vector3(spot[0], 0.0, spot[2])
		crown.height = spot[1]
		crown.reach = spot[3]
		crown.count = spot[4]
		crown.size = TUFT
		crown.number = index
		crown.is_pink = true
		add_child(crown)
	add_child(_petals())


func _petals() -> GPUParticles3D:
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	process.emission_ring_axis = Vector3.UP
	process.emission_ring_height = 10.0
	process.emission_ring_radius = 42.0
	process.emission_ring_inner_radius = 8.0
	process.direction = Vector3.UP
	process.spread = 20.0
	process.initial_velocity_min = 1.6
	process.initial_velocity_max = 3.4
	process.gravity = Vector3(0.0, 0.12, 0.0)
	process.orbit_velocity_min = 0.004
	process.orbit_velocity_max = 0.012
	process.angle_max = 360.0
	process.angular_velocity_min = -90.0
	process.angular_velocity_max = 90.0
	process.scale_min = 0.6
	process.scale_max = 1.4
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.12, 0.8, 1.0])
	fade.colors = PackedColorArray([Color(PETAL_COLOR, 0.0), PETAL_COLOR, PETAL_COLOR, Color(PETAL_COLOR, 0.0)])
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	process.color_ramp = ramp
	var paint := StandardMaterial3D.new()
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	paint.vertex_color_use_as_albedo = true
	var petal := SphereMesh.new()
	petal.radius = 0.16
	petal.height = 0.14
	petal.radial_segments = 6
	petal.rings = 2
	petal.material = paint
	var petals := GPUParticles3D.new()
	petals.name = "Petals"
	petals.amount = 220
	petals.lifetime = 18.0
	petals.preprocess = 18.0
	petals.process_material = process
	petals.draw_pass_1 = petal
	petals.position.y = 6.0
	petals.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	petals.visibility_aabb = AABB(Vector3(-55.0, -8.0, -55.0), Vector3(110.0, 100.0, 110.0))
	petals.visibility_range_end = 320.0
	return petals
