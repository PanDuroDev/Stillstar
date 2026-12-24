class_name CombatEffects
extends Node3D
## Short-lived flashes, sparks, tracers, numbers, and sounds in world space.
## Any fighter may use it through CombatEffects.of(node).

enum Shape { DISC, STAR, RING, STREAK }

const GROUP := &"combat_effects"
const GLOW := preload("res://resources/shaders/combat_glow.gdshader")
const SOUND_FOLDER := "res://assets/audio/combat/%s.wav"
const PILLAR := preload("res://resources/shaders/energy_pillar.gdshader")
const SHOCK := preload("res://resources/shaders/ground_shock.gdshader")
const DUST := preload("res://resources/shaders/dust_puff.gdshader")
const SCREEN := preload("res://resources/shaders/screen_impact.gdshader")
const DUST_COLOR := Color(0.93, 0.9, 0.82)
const STONE_COLOR := Color(0.42, 0.36, 0.33)
## The two-tone picture of the greatest blows lasts only this long.
const IMPACT_TIME := 0.07
const VOICES := 12
const LIME := Color(0.72, 1.0, 0.1)
const VIOLET := Color(0.55, 0.3, 1.0)

var _materials: Dictionary[String, ShaderMaterial] = {}
var _sounds: Dictionary[StringName, AudioStream] = {}
var _voices: Array[AudioStreamPlayer3D] = []
var _next_voice: int = 0
var _quad := QuadMesh.new()
var _dust_material: ShaderMaterial
var _screen: ColorRect
var _screen_material: ShaderMaterial
var _screen_lines: float = 0.0
var _screen_seconds: float = 1.0
var _screen_left: float = 0.0
var _impact: float = 0.0
var _impact_left: float = 0.0


## Finds the shared effects node, or adds one beside the running scene.
static func of(node: Node) -> CombatEffects:
	var tree := node.get_tree()
	var found := tree.get_first_node_in_group(GROUP) as CombatEffects
	if found == null:
		found = CombatEffects.new()
		found.name = "CombatEffects"
		found.add_to_group(GROUP)
		var home: Node = tree.current_scene if tree.current_scene != null else tree.root
		home.add_child(found)
	return found


func _ready() -> void:
	top_level = true
	for _index in range(VOICES):
		var voice := AudioStreamPlayer3D.new()
		voice.unit_size = 12.0
		voice.max_distance = 90.0
		add_child(voice)
		_voices.append(voice)
	_dust_material = ShaderMaterial.new()
	_dust_material.shader = DUST
	var layer := CanvasLayer.new()
	layer.layer = 0
	add_child(layer)
	_screen_material = ShaderMaterial.new()
	_screen_material.shader = SCREEN
	_screen = ColorRect.new()
	_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	_screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen.material = _screen_material
	_screen.visible = false
	layer.add_child(_screen)


func _process(delta: float) -> void:
	if not _screen.visible:
		return
	_screen_left = maxf(_screen_left - delta, 0.0)
	_impact_left = maxf(_impact_left - delta, 0.0)
	_screen.visible = _screen_left > 0.0 or _impact_left > 0.0
	_screen_material.set_shader_parameter(&"lines", _screen_lines * _screen_left / _screen_seconds)
	_screen_material.set_shader_parameter(&"impact", _impact if _impact_left > 0.0 else 0.0)
	_screen_material.set_shader_parameter(&"aspect", _screen.size.x / maxf(_screen.size.y, 1.0))


## Speed lines, and with an impact above 0 a single two-tone picture.
func screen(lines: float, impact: float, seconds: float) -> void:
	if lines >= _screen_lines * _screen_left / _screen_seconds:
		_screen_lines = lines
		_screen_seconds = seconds
		_screen_left = seconds
	if impact > 0.0:
		_impact = impact
		_impact_left = IMPACT_TIME
	_screen.visible = true


func ground_below(point: Vector3, depth: float) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(point, point + Vector3.DOWN * depth, 1)
	for body: Node in get_tree().get_nodes_in_group(&"player"):
		query.exclude = [(body as CollisionObject3D).get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query)


func ground_shock(point: Vector3, normal: Vector3, size: float, seconds: float) -> void:
	var material := ShaderMaterial.new()
	material.shader = SHOCK
	material.set_shader_parameter(&"seed", randf() * 40.0)
	var sheet := _shape(PlaneMesh.new(), material, seconds)
	sheet.global_transform = Transform3D(
		Basis(Quaternion(Vector3.UP, normal)).scaled_local(Vector3.ONE * size * 0.5), point + normal * 0.06
	)


func pillar(point: Vector3, radius: float, height: float, color: Color, seconds: float) -> void:
	var tube := CylinderMesh.new()
	tube.top_radius = radius * 1.25
	tube.bottom_radius = radius
	tube.height = height
	tube.cap_top = false
	tube.cap_bottom = false
	var material := ShaderMaterial.new()
	material.shader = PILLAR
	material.set_shader_parameter(&"color", color)
	_shape(tube, material, seconds).global_position = point + Vector3.UP * height * 0.5


## A mesh whose shader plays from progress 0 to 1 and then goes.
func _shape(mesh: Mesh, material: ShaderMaterial, seconds: float) -> MeshInstance3D:
	var sheet := MeshInstance3D.new()
	sheet.mesh = mesh
	sheet.material_override = material
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sheet)
	var tween := sheet.create_tween()
	tween.tween_method(
		func(value: float) -> void: material.set_shader_parameter(&"progress", value), 0.0, 1.0, seconds
	)
	tween.tween_callback(sheet.queue_free)
	return sheet


func light(point: Vector3, color: Color, energy: float, reach: float, seconds: float) -> void:
	var lamp := OmniLight3D.new()
	lamp.light_color = color.lightened(0.3)
	lamp.light_energy = energy
	lamp.omni_range = reach
	add_child(lamp)
	lamp.global_position = point
	var tween := lamp.create_tween()
	tween.tween_property(lamp, ^"light_energy", 0.0, seconds).set_ease(Tween.EASE_OUT)
	tween.tween_callback(lamp.queue_free)


func spray_dust(
	point: Vector3, along: Vector3, size: float, count: int, mesh_scale: float = 1.0
) -> void:
	var puff := QuadMesh.new()
	puff.size = Vector2.ONE * mesh_scale
	puff.material = _dust_material
	var spray := _spray(puff, point, along, count, 0.6)
	spray.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	spray.emission_sphere_radius = size * 0.25
	spray.spread = 80.0
	spray.initial_velocity_min = size * 1.6
	spray.initial_velocity_max = size * 3.6
	spray.damping_min = size * 4.0
	spray.damping_max = size * 6.0
	spray.gravity = Vector3.UP * 0.5
	spray.scale_amount_min = 0.3 + size * 0.18
	spray.scale_amount_max = 0.5 + size * 0.4
	spray.color = DUST_COLOR


func spray_stones(
	point: Vector3, along: Vector3, size: float, count: int, mesh_scale: float = 1.0
) -> void:
	var stone := PrismMesh.new()
	stone.size = Vector3(0.12, 0.1, 0.1) * mesh_scale
	var material := StandardMaterial3D.new()
	material.albedo_color = STONE_COLOR
	material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	stone.material = material
	var spray := _spray(stone, point, along, count, 0.8)
	spray.spread = 55.0
	spray.initial_velocity_min = 2.5
	spray.initial_velocity_max = 2.5 + size * 1.1
	spray.gravity = Vector3.DOWN * 13.0
	spray.angular_velocity_min = -500.0
	spray.angular_velocity_max = 500.0
	spray.scale_amount_min = 0.5
	spray.scale_amount_max = 1.7


func spray_sparks(
	point: Vector3, along: Vector3, speed: float, count: int, color: Color, mesh_scale: float = 1.0
) -> void:
	var needle := BoxMesh.new()
	needle.size = Vector3(0.025, 0.34, 0.025) * mesh_scale
	var material := StandardMaterial3D.new()
	material.albedo_color = color.lightened(0.45)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	needle.material = material
	var spray := _spray(needle, point, along, count, 0.4)
	spray.set_particle_flag(CPUParticles3D.PARTICLE_FLAG_ALIGN_Y_TO_VELOCITY, true)
	spray.spread = 60.0
	spray.initial_velocity_min = speed * 0.7
	spray.initial_velocity_max = speed * 1.9
	spray.damping_min = speed
	spray.damping_max = speed * 2.0
	spray.gravity = Vector3.DOWN * 6.0


func _spray(mesh: Mesh, point: Vector3, along: Vector3, count: int, seconds: float) -> CPUParticles3D:
	var spray := CPUParticles3D.new()
	spray.mesh = mesh
	spray.amount = maxi(count, 1)
	spray.lifetime = seconds
	spray.lifetime_randomness = 0.4
	spray.one_shot = true
	spray.explosiveness = 1.0
	spray.direction = along
	spray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var shrink := Curve.new()
	shrink.add_point(Vector2(0.0, 0.7))
	shrink.add_point(Vector2(0.2, 1.0))
	shrink.add_point(Vector2(1.0, 0.25))
	spray.scale_amount_curve = shrink
	var ramp := Gradient.new()
	ramp.set_color(0, Color.WHITE)
	ramp.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	spray.color_ramp = ramp
	add_child(spray)
	spray.global_position = point
	# Emission begins as the node enters the tree, before its place and speed are set.
	spray.restart.call_deferred()
	get_tree().create_timer(seconds * 1.5).timeout.connect(spray.queue_free)
	return spray



func play_sound(sound: StringName, point: Vector3, volume_db: float = 0.0) -> void:
	if not _sounds.has(sound):
		var path := SOUND_FOLDER % sound
		_sounds[sound] = load(path) as AudioStream if ResourceLoader.exists(path) else null
	if _sounds[sound] == null:
		return
	var voice := _voices[_next_voice]
	_next_voice = (_next_voice + 1) % _voices.size()
	voice.stream = _sounds[sound]
	voice.global_position = point
	voice.volume_db = volume_db
	voice.pitch_scale = randf_range(0.94, 1.06)
	voice.play()


## One flat shape that grows from one size to another while it fades.
func flash(
	shape: Shape, point: Vector3, color: Color, from_size: float, to_size: float,
	seconds: float, roll: float = 0.0
) -> void:
	var sheet := _sheet(shape, color, true)
	add_child(sheet)
	sheet.global_transform = Transform3D(Basis.from_scale(Vector3.ONE * from_size), point)
	var tween := sheet.create_tween().set_parallel()
	tween.tween_property(sheet, ^"scale", Vector3.ONE * to_size, seconds).set_ease(
		Tween.EASE_OUT
	).set_trans(Tween.TRANS_CUBIC)
	tween.tween_method(_set_fade.bind(sheet), 1.0, 0.0, seconds).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(sheet.queue_free)
	if roll != 0.0:
		sheet.rotate_z(roll)


## A line of light between two points.
func streak(from: Vector3, to: Vector3, color: Color, width: float, seconds: float) -> void:
	var length := from.distance_to(to)
	if length < 0.05:
		return
	var sheet := _sheet(Shape.STREAK, color, false)
	add_child(sheet)
	var along := from.direction_to(to)
	var camera := get_viewport().get_camera_3d()
	var towards := Vector3.UP if camera == null else from.direction_to(camera.global_position)
	var across := along.cross(towards)
	if across.length_squared() < 1e-4:
		across = along.cross(Vector3.RIGHT)
	across = across.normalized()
	sheet.global_transform = Transform3D(
		Basis(across * width, along * length, across.cross(along)), (from + to) * 0.5
	)
	var tween := sheet.create_tween()
	tween.tween_method(_set_fade.bind(sheet), 1.0, 0.0, seconds)
	tween.tween_callback(sheet.queue_free)


## The burst of a blow: a star, a ring, and splinters thrown along the blow.
func impact(point: Vector3, along: Vector3, color: Color, size: float) -> void:
	flash(Shape.STAR, point, color.lightened(0.5), size * 0.5, size * 1.5, 0.12)
	flash(Shape.RING, point, color, size * 0.3, size * 1.9, 0.22)
	for index in range(6):
		var scatter := Vector3(randf_range(-1, 1), randf_range(-0.6, 1), randf_range(-1, 1))
		var way := (along.normalized() + scatter * 0.8).normalized()
		var start := point + way * size * 0.25
		var tone := color if index % 2 == 0 else VIOLET
		streak(start, start + way * size * randf_range(0.7, 1.5), tone, 0.05 * size + 0.02, 0.18)


func number(point: Vector3, amount: float, color: Color, is_big: bool) -> void:
	var label := Label3D.new()
	label.text = str(roundi(amount))
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.fixed_size = true
	label.pixel_size = 0.0011
	label.font_size = 58 if is_big else 40
	label.outline_size = 14
	label.modulate = color
	label.outline_modulate = Color(0.06, 0.03, 0.12)
	label.render_priority = 10
	label.outline_render_priority = 9
	add_child(label)
	var side := Vector3(randf_range(-0.35, 0.35), randf_range(0.0, 0.25), randf_range(-0.35, 0.35))
	label.global_position = point + side
	label.scale = Vector3.ONE * 1.6
	var tween := label.create_tween()
	tween.tween_property(label, ^"scale", Vector3.ONE, 0.12).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, ^"position:y", label.position.y + 0.55, 0.5)
	tween.parallel().tween_property(label, ^"modulate:a", 0.0, 0.5).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(label, ^"outline_modulate:a", 0.0, 0.5).set_ease(Tween.EASE_IN)
	tween.tween_callback(label.queue_free)


## Drops a copy of a small part, such as an empty magazine, to the ground below.
func drop(part: Node3D) -> void:
	var copy := part.duplicate() as Node3D
	add_child(copy)
	copy.global_transform = part.global_transform
	var start := copy.global_position
	var query := PhysicsRayQueryParameters3D.create(start, start + Vector3.DOWN * 4.0, 1)
	var found := get_world_3d().direct_space_state.intersect_ray(query)
	var floor_height: float = found["position"].y if not found.is_empty() else start.y - 1.0
	var fall := sqrt(2.0 * maxf(start.y - floor_height, 0.01) / 9.8)
	var tween := copy.create_tween()
	tween.tween_property(copy, ^"global_position:y", floor_height + 0.03, fall).set_ease(
		Tween.EASE_IN
	).set_trans(Tween.TRANS_QUAD)
	tween.parallel().tween_property(copy, ^"rotation:x", copy.rotation.x + 1.4, fall)
	tween.tween_interval(3.0)
	tween.tween_callback(copy.queue_free)


func _sheet(shape: Shape, color: Color, is_billboard: bool) -> MeshInstance3D:
	var key := "%d%s%s" % [shape, color.to_html(), is_billboard]
	if not _materials.has(key):
		var material := ShaderMaterial.new()
		material.shader = GLOW
		material.set_shader_parameter(&"shape", shape)
		material.set_shader_parameter(&"color", color)
		material.set_shader_parameter(&"billboard", is_billboard)
		_materials[key] = material
	var sheet := MeshInstance3D.new()
	sheet.mesh = _quad
	sheet.material_override = _materials[key]
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return sheet


func _set_fade(value: float, sheet: MeshInstance3D) -> void:
	sheet.set_instance_shader_parameter(&"fade", value)
