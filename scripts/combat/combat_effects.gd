class_name CombatEffects
extends Node3D
## Short-lived flashes, sparks, tracers, numbers, and sounds in world space.
## Dust belongs to GroundDust, which knows the area.
## Any fighter may use it through CombatEffects.of(node).

enum Shape { DISC, STAR, RING, STREAK }
## Drawn shapes with hard edges, for blows.
enum Paint { BURST, CUT, RING }

const GROUP := &"combat_effects"
const GLOW := preload("res://resources/shaders/combat_glow.gdshader")
const PAINT := preload("res://resources/shaders/painted_hit.gdshader")
const PILLAR := preload("res://resources/shaders/energy_pillar.gdshader")
const SHOCK := preload("res://resources/shaders/ground_shock.gdshader")
const SCREEN := preload("res://resources/shaders/screen_impact.gdshader")
## The two-tone picture of the greatest blows lasts only this long.
const IMPACT_TIME := 0.07
const LIME := Color(0.72, 1.0, 0.1)
const VIOLET := Color(0.55, 0.3, 1.0)

## Damage numbers take turns at both sides of the blow, clear of the middle and of the
## enemy's bar above, so that fast shots stay readable.
const NUMBER_PLACES: Array[Vector2] = [
	Vector2(1.0, 0.1), Vector2(-1.0, 0.1), Vector2(1.35, -0.55), Vector2(-1.35, -0.55), Vector2(1.0, -1.2), Vector2(-1.0, -1.2),
]

var _materials: Dictionary[String, ShaderMaterial] = {}
var _sounds := SoundBank.new()
var _quad := QuadMesh.new()
var _splinter := _build_splinter()
var _tile := PrismMesh.new()
var _screen: ColorRect
var _screen_material: ShaderMaterial
var _screen_lines: float = 0.0
var _screen_seconds: float = 1.0
var _screen_left: float = 0.0
var _impact: float = 0.0
var _impact_left: float = 0.0
var _number_turn: int = 0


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
	_sounds.name = "Sounds"
	add_child(_sounds)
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


func spray_sparks(
	point: Vector3, along: Vector3, speed: float, count: int, color: Color, mesh_scale: float = 1.0
) -> void:
	var spray := _spray(_splinter, point, along, count, 0.4)
	_tint(spray, color)
	spray.scale_amount_min = mesh_scale * 0.6
	spray.scale_amount_max = mesh_scale * 1.3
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
	shrink.add_point(Vector2(1.0, 0.0))
	spray.scale_amount_curve = shrink
	add_child(spray)
	spray.global_position = point
	# Emission begins as the node enters the tree, before its place and speed are set.
	spray.restart.call_deferred()
	get_tree().create_timer(seconds * 1.5).timeout.connect(spray.queue_free)
	return spray


## Three flat tones instead of one, like the drawn shapes.
func _tint(spray: CPUParticles3D, color: Color) -> void:
	var tones := Gradient.new()
	tones.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	tones.offsets = PackedFloat32Array([0.0, 0.3, 0.8])
	tones.colors = PackedColorArray([Color.WHITE, color, VIOLET])
	spray.color_initial_ramp = tones
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	spray.material_override = material


## A thin crystal, wide near its head and pointed at both ends.
static func _build_splinter() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in range(4):
		var from := Vector3(cos(TAU * index / 4), 0.0, sin(TAU * index / 4)) * 0.03 + Vector3.UP * 0.08
		var to := Vector3(cos(TAU * (index + 1) / 4), 0.0, sin(TAU * (index + 1) / 4)) * 0.03 + Vector3.UP * 0.08
		for corner: Vector3 in [Vector3.UP * 0.2, from, to, Vector3.DOWN * 0.24, to, from]:
			tool.add_vertex(corner)
	return tool.commit()


## Slow small tiles, as weapons are made of.
func scatter_tiles(point: Vector3, along: Vector3, count: int, color: Color) -> void:
	_tile.size = Vector3(0.05, 0.05, 0.012)
	var spray := _spray(_tile, point, along, count, 0.45)
	_tint(spray, color)
	spray.scale_amount_min = 0.5
	spray.scale_amount_max = 1.3
	spray.spread = 70.0
	spray.initial_velocity_min = 0.4
	spray.initial_velocity_max = 1.8
	spray.damping_min = 1.0
	spray.damping_max = 3.0
	spray.gravity = Vector3.UP * 0.8
	spray.angle_min = -180.0
	spray.angle_max = 180.0


## One drawn shape, `size` metres wide, which plays once. `turn` rolls it on the screen.
func paint(kind: Paint, point: Vector3, color: Color, size: float, seconds: float, turn: float = 0.0) -> void:
	var key := "paint%d%s" % [kind, color.to_html()]
	if not _materials.has(key):
		var material := ShaderMaterial.new()
		material.shader = PAINT
		material.set_shader_parameter(&"shape", kind)
		material.set_shader_parameter(&"color", color)
		# Cuts lie over bursts, and bursts over rings.
		material.render_priority = [2, 3, 1][kind]
		_materials[key] = material
	var sheet := MeshInstance3D.new()
	sheet.mesh = _quad
	sheet.material_override = _materials[key]
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sheet)
	sheet.global_transform = Transform3D(Basis.from_scale(Vector3.ONE * maxf(size, 0.001)), point)
	sheet.set_instance_shader_parameter(&"seed", randf() * 20.0)
	sheet.set_instance_shader_parameter(&"turn", turn)
	var tween := sheet.create_tween()
	tween.tween_method(
		func(value: float) -> void: sheet.set_instance_shader_parameter(&"progress", value), 0.0, 1.0, seconds
	)
	tween.tween_callback(sheet.queue_free)


## A drawn cut that lies on the screen the way `along` runs in the world.
func cut_mark(point: Vector3, along: Vector3, color: Color, size: float, seconds: float, tilt: float = 0.0) -> void:
	paint(Paint.CUT, point, color, size, seconds, _turn_of(along) + tilt)


func _turn_of(along: Vector3) -> float:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return 0.0
	return atan2(along.dot(camera.global_basis.y), along.dot(camera.global_basis.x))


## Fire at the mouth of a gun: a burst, a long flame along the shot, and a short one across.
func muzzle(point: Vector3, along: Vector3, color: Color, size: float) -> void:
	var way := along.normalized()
	paint(Paint.BURST, point + way * size * 0.15, color, size, 0.09, randf() * TAU)
	cut_mark(point + way * size * 0.45, way, color, size * 2.0, 0.1)
	cut_mark(point, way, color, size * 1.3, 0.07, PI * 0.5)
	spray_sparks(point, way, 3.0, 3, color, 0.45)


func sounds() -> SoundBank:
	return _sounds


func play_sound(
	sound: StringName, point: Vector3, volume_db: float = 0.0, rank := SoundBank.Rank.WORLD, pitch: float = 1.0
) -> AudioStreamPlayer3D:
	return _sounds.play(sound, point, volume_db, rank, pitch)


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


## The burst of a blow: spikes, a cut along the blow, a torn ring, and splinters thrown on.
func impact(point: Vector3, along: Vector3, color: Color, size: float) -> void:
	paint(Paint.BURST, point, color, size * 2.7, 0.22, randf() * TAU)
	paint(Paint.RING, point, VIOLET, size * 3.0, 0.32, randf() * TAU)
	if size > 0.5:
		cut_mark(point, along, color, size * 5.0, 0.26)
		light(point, color, 0.5 + size * 0.5, 2.0 + size * 1.5, 0.14)
	spray_sparks(point, along, 2.0 + size * 3.0, roundi(4.0 + size * 9.0), color, 0.5 + size * 0.45)


## The damage of one blow. Numbers of quick blows take turns at three places, so they can
## be told apart.
func number(point: Vector3, amount: float, color: Color, is_big: bool) -> void:
	var label := Label3D.new()
	label.text = str(roundi(amount))
	label.font = UiStyle.heavy()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.fixed_size = true
	label.pixel_size = 0.0011
	var camera := get_viewport().get_camera_3d()
	# A scope would magnify the number, and its distance from the target, with everything else.
	var shrink := 1.0
	if camera != null:
		shrink = minf(tan(deg_to_rad(camera.fov * 0.5)) / tan(deg_to_rad(35.0)), 1.0)
	label.pixel_size *= shrink
	label.font_size = 74 if is_big else 46
	label.outline_size = 22 if is_big else 16
	label.modulate = color
	label.outline_modulate = UiStyle.INK
	label.render_priority = 10
	label.outline_render_priority = 9
	add_child(label)
	_number_turn = (_number_turn + 1) % NUMBER_PLACES.size()
	var right := camera.global_basis.x if camera != null else Vector3.RIGHT
	# The letters keep their size on the screen, so far away they need more room in the world.
	var room := camera.global_position.distance_to(point) * 0.085 * shrink if camera != null else 0.6
	var place := NUMBER_PLACES[_number_turn]
	label.global_position = point + (right * place.x + Vector3.UP * place.y) * room
	label.scale = Vector3.ONE * (1.9 if is_big else 1.5)
	var tween := label.create_tween()
	tween.tween_property(label, ^"scale", Vector3.ONE, 0.12).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tween.tween_property(label, ^"position:y", label.position.y + room * 0.3, 0.55).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	# It stays whole long enough to be read, then goes quickly.
	for part: NodePath in [^"modulate:a", ^"outline_modulate:a"]:
		tween.parallel().tween_property(label, part, 0.0, 0.18).set_delay(0.37)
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
