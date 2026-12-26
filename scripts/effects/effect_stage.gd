class_name EffectStage
extends Node3D
## Plays every drawn effect of the world from pools that are made once. A pool that is full
## gives up its oldest picture, so no fight can cost more than the pools hold. Everything here
## is a shape with a tone: docs/effects.md says which to take.

enum Shape { BURST, CUT, RING, GLINT, TRACER, MUZZLE }
enum Piece { SPLINTER, TILE, DROP, PETAL }
enum Ground { SHOCK, WAVE, CIRCLE, SLICE, LANE, PATCH, MARK, RIPPLE }

const SHAPE_SHADER := preload("res://resources/shaders/effect_shape.gdshader")
const SHARD_SHADER := preload("res://resources/shaders/effect_shards.gdshader")
const PUFF_SHADER := preload("res://resources/shaders/effect_puffs.gdshader")
const GROUND_SHADER := preload("res://resources/shaders/effect_ground.gdshader")
const BOLT_SHADER := preload("res://resources/shaders/effect_bolt.gdshader")
const SPIRE_SHADER := preload("res://resources/shaders/effect_spires.gdshader")
const SOLID_SHADER := preload("res://resources/shaders/effect_solid.gdshader")
const ARC_SHADER := preload("res://resources/shaders/swing_arc.gdshader")
const TRAIL_SHADER := preload("res://resources/shaders/slash_trail.gdshader")
const WEAR := preload("res://assets/effects/wear.png")

## How many of each may be seen at once.
const SHAPE_COUNTS: Array[int] = [16, 20, 14, 10, 36, 8]
const SHARD_COUNTS: Array[int] = [18, 14, 6, 8]
const PUFF_COUNT := 14
## Warnings and burning ground belong to their enemies; these are the shocks, waves, and marks.
const GROUND_COUNTS: Dictionary[Ground, int] = { Ground.SHOCK: 6, Ground.WAVE: 8, Ground.MARK: 24, Ground.RIPPLE: 4 }
const SPIRE_COUNT := 4
const ARC_COUNT := 10
const LIGHT_COUNT := 6
const CASING_COUNT := 14
## Pieces in one burst of shards or puffs.
const MOST_SHARDS := 32
const MOST_PUFFS := 14
## Beyond the first distance only shapes and tracers are drawn, beyond the second only the
## largest of them. A scope brings both closer.
const DETAIL_RANGE := 25.0
const SHAPE_RANGE := 55.0
## A shape that covers this share of its distance is drawn however far away it is: the hit of a
## sniper must be seen through the scope.
const LEAST_SHARE := 0.03
## Above and below a picture on the ground, in which it still finds ground.
const GROUND_DEPTH := 0.7
## Below this share of its length a direction points at the camera.
const FORESHORTENED := 0.45
const SLANT := 0.62
## Cuts lie over bursts, bursts over rings, and the ground under all of them.
const PRIORITIES: Array[int] = [2, 3, 1, 5, 2, 4]


class Slot:
	var sheet: GeometryInstance3D
	var pool: Array
	var clock: float = 0.0
	var seconds: float = 1.0
	var play: Vector4
	var is_busy: bool = false


class Casing:
	var sheet: MeshInstance3D
	var speed: Vector3
	var spin: Vector3
	var floor_height: float
	var left: float = 0.0
	var has_bounced: bool = false


static var _materials: Dictionary[String, ShaderMaterial] = {}
static var _bolt_mesh: ArrayMesh

var _pools: Dictionary[StringName, Array] = {}
var _next: Dictionary[StringName, int] = {}
var _busy: Array[Slot] = []
var _arcs: Array[SwingArc] = []
var _next_arc: int = 0
var _lights: Array[OmniLight3D] = []
var _light_left := PackedFloat32Array()
var _light_seconds := PackedFloat32Array()
var _light_energy := PackedFloat32Array()
var _next_light: int = 0
var _casings: Array[Casing] = []
var _next_casing: int = 0


func _ready() -> void:
	top_level = true
	var quad := QuadMesh.new()
	for kind: Shape in Shape.values():
		_fill(&"shape%d" % kind, SHAPE_COUNTS[kind], quad, shape_material(kind))
	var pieces: Array[Mesh] = [_splinter(), _tile(), _drop(), _petal()]
	for piece: Piece in Piece.values():
		var burst := _burst_of(pieces[piece], MOST_SHARDS)
		_fill(&"shard%d" % piece, SHARD_COUNTS[piece], burst, _material(SHARD_SHADER))
	_fill(&"puff", PUFF_COUNT, _burst_of(quad, MOST_PUFFS), _material(PUFF_SHADER))
	var box := BoxMesh.new()
	box.size = Vector3.ONE * 2.0
	for kind in GROUND_COUNTS:
		_fill(&"ground%d" % kind, GROUND_COUNTS[kind], box, ground_material(kind))
	_fill(&"spire", SPIRE_COUNT, _burst_of(_spire(), 11), _material(SPIRE_SHADER))
	for _index in range(ARC_COUNT):
		var arc := SwingArc.new()
		_arcs.append(arc)
		add_child(arc)
	for _index in range(LIGHT_COUNT):
		var lamp := OmniLight3D.new()
		lamp.visible = false
		lamp.light_specular = 0.0
		add_child(lamp)
		_lights.append(lamp)
		_light_left.append(0.0)
		_light_seconds.append(1.0)
		_light_energy.append(0.0)
	var brass := CylinderMesh.new()
	brass.top_radius = 0.011
	brass.bottom_radius = 0.013
	brass.height = 0.055
	brass.radial_segments = 6
	brass.rings = 1
	for _index in range(CASING_COUNT):
		var casing := Casing.new()
		casing.sheet = _new_sheet(brass, _material(SOLID_SHADER))
		EffectPalette.tone(&"fall").give(casing.sheet)
		_casings.append(casing)


# --- What can be played -----------------------------------------------------------


## One drawn shape, `size` metres wide, turned on the screen by `turn`. A burst `lean`s along
## its turn; a ring with a lean between 0 and 1 is only that share of a circle.
func shape(
	kind: Shape, point: Vector3, tone: EffectTone, size: float, seconds: float,
	turn: float = 0.0, lean: float = 0.0, delay: float = 0.0
) -> void:
	var away := seen_distance(point)
	if away > (SHAPE_RANGE if size > 0.6 else DETAIL_RANGE) and size < away * LEAST_SHARE:
		return
	var slot := _take(&"shape%d" % kind, tone, seconds, delay)
	slot.play.z = turn
	slot.sheet.global_transform = Transform3D(Basis.from_scale(Vector3.ONE * maxf(size, 0.001)), point)
	slot.sheet.set_instance_shader_parameter(&"form", Vector4(lean, 0.0, 0.0, 0.0))


## A cut that lies on the screen as `along` runs in the world.
func cut(
	point: Vector3, along: Vector3, tone: EffectTone, size: float, seconds: float,
	tilt: float = 0.0, delay: float = 0.0
) -> void:
	shape(Shape.CUT, point, tone, size, seconds, turn_of(along) + tilt, 0.0, delay)


## A stroke of light that runs from one point to another; `tail` is the share that it covers.
func tracer(
	from: Vector3, to: Vector3, tone: EffectTone, width: float, seconds: float, tail: float = 0.35,
	delay: float = 0.0
) -> void:
	var length := from.distance_to(to)
	if length < 0.05 or (detail_at(from) > 1 and detail_at(to) > 1):
		return
	var slot := _take(&"shape%d" % Shape.TRACER, tone, seconds, delay)
	slot.sheet.global_transform = _along(from, to, width)
	slot.sheet.set_instance_shader_parameter(&"form", Vector4(tail, 0.0, 0.0, 0.0))


## Fire at the mouth of a gun. `variant` is 0 for a pistol, 1 for a rifle, 2 for a brake.
func fire(point: Vector3, along: Vector3, tone: EffectTone, size: float, variant: int, seconds: float) -> void:
	if detail_at(point) > 1:
		return
	var slot := _take(&"shape%d" % Shape.MUZZLE, tone, seconds, 0.0)
	slot.play.w = variant
	slot.sheet.global_transform = _along(point, point + along.normalized() * size, size * 0.75)


## Solid pieces thrown along `way`; `spread` goes from 0, a line, over 1, a half ball, to 2.
func shards(
	piece: Piece, point: Vector3, way: Vector3, tone: EffectTone, count: int, speed: float,
	size: float, seconds: float, spread: float = 0.7, fall: float = 9.0, floor_below: float = 60.0
) -> void:
	if detail_at(point) > 0 or count <= 0:
		return
	var slot := _take(&"shard%d" % piece, tone, seconds, 0.0)
	var is_tumbling := 1.0 if piece == Piece.TILE or piece == Piece.PETAL else 0.0
	slot.sheet.global_transform = Transform3D(Basis.IDENTITY, point)
	slot.sheet.set_instance_shader_parameter(
		&"form", Vector4(size, clampf(float(count) / MOST_SHARDS, 0.0, 1.0), -floor_below, is_tumbling)
	)
	_give_flight(slot.sheet, way, spread, speed, 4.5, fall, seconds)


## Drawn flames, or with `is_smoke` a cloud in the light of the hour.
func puffs(
	point: Vector3, way: Vector3, tone: EffectTone, count: int, speed: float, size: float,
	seconds: float, spread: float = 0.5, is_smoke: bool = false, drag: float = 3.0
) -> void:
	if detail_at(point) > 0 or count <= 0:
		return
	var slot := _take(&"puff", tone, seconds, 0.0)
	slot.play.w = 1.0 if is_smoke else 0.0
	slot.sheet.global_transform = Transform3D(Basis.IDENTITY, point)
	slot.sheet.set_instance_shader_parameter(
		&"form", Vector4(size, clampf(float(count) / MOST_PUFFS, 0.0, 1.0), 0.0, 0.0)
	)
	_give_flight(slot.sheet, way, spread, speed, drag, -0.8, seconds)


## A shock, a wave, or a mark thrown onto the ground or a wall, `reach` metres from its middle.
## A ripple is a wave that lies on its own plane, for water, instead of on what is below.
func ground(
	kind: Ground, point: Vector3, normal: Vector3, tone: EffectTone, reach: float, seconds: float,
	width: float = 0.12, delay: float = 0.0
) -> void:
	if detail_at(point) > (0 if kind == Ground.MARK else 1):
		return
	var slot := _take(&"ground%d" % kind, tone, seconds, delay)
	var depth := minf(GROUND_DEPTH, reach) if kind != Ground.MARK else 0.12
	slot.sheet.global_transform = ground_place(point, normal, Vector3.FORWARD, reach, depth)
	slot.sheet.set_instance_shader_parameter(&"form", Vector4(width, 0.0, 0.0, 0.0))


## Crystals driven out of the ground in a ring.
func spires(point: Vector3, tone: EffectTone, radius: float, height: float, seconds: float) -> void:
	if detail_at(point) > 1:
		return
	var slot := _take(&"spire", tone, seconds, 0.0)
	slot.sheet.global_transform = Transform3D(Basis.IDENTITY, point)
	slot.sheet.set_instance_shader_parameter(&"form", Vector4(radius, height, 0.0, 0.0))


## A short light on what stands near. Bright ones count as flashes.
func light(point: Vector3, tone: EffectTone, energy: float, reach: float, seconds: float) -> void:
	if detail_at(point) > 0:
		return
	var index := _next_light
	_next_light = (_next_light + 1) % LIGHT_COUNT
	var lamp := _lights[index]
	# Half white, or bright ground would take the colour of the light and glow.
	lamp.light_color = tone.base.lerp(Color.WHITE, 0.55)
	lamp.omni_range = reach
	lamp.global_position = point
	lamp.visible = true
	_light_energy[index] = energy * lerpf(0.4, 1.0, EffectScreen.flashes)
	_light_left[index] = seconds
	_light_seconds[index] = seconds
	lamp.light_energy = _light_energy[index]


## The crescent of a blow; see SwingArc.
func arc(
	grips: PackedVector3Array, tips: PackedVector3Array, size: float, tone: EffectTone,
	sweep_time: float, fade_time: float, thickness: float, layer: int = 1, is_held := Callable()
) -> SwingArc:
	var next := _arcs[_next_arc]
	_next_arc = (_next_arc + 1) % ARC_COUNT
	next.begin(grips, tips, size, tone, sweep_time, fade_time, thickness, layer)
	next.is_held = is_held
	return next


## An empty case leaves the gun, bounces once, and lies for a moment.
func casing(point: Vector3, speed: Vector3, size: float) -> void:
	if detail_at(point) > 0:
		return
	var next := _casings[_next_casing]
	_next_casing = (_next_casing + 1) % CASING_COUNT
	var below := GroundKind.below(self, point, 3.0)
	next.floor_height = (below["position"] as Vector3).y + 0.012 if not below.is_empty() else point.y - 3.0
	next.speed = speed
	next.spin = Vector3(randf_range(-14, 14), randf_range(-8, 8), randf_range(-14, 14))
	next.left = 1.6
	next.has_bounced = false
	next.sheet.global_transform = Transform3D(Basis.from_scale(Vector3.ONE * size), point)
	next.sheet.visible = true


# --- Shared with warnings, burning ground, projectiles, and tests ---------------------


static func shape_material(kind: Shape) -> ShaderMaterial:
	var material := _material(SHAPE_SHADER, kind)
	material.render_priority = PRIORITIES[kind]
	return material


static func ground_material(kind: Ground) -> ShaderMaterial:
	var material := _material(GROUND_SHADER, kind)
	# Over the water, which is drawn between the ground and everything else.
	material.render_priority = 1 if kind == Ground.RIPPLE else -1
	return material


## The picture of a projectile. Its owner moves it and sets `play` and `form`; -z is its way.
static func bolt() -> MeshInstance3D:
	if _bolt_mesh == null:
		_bolt_mesh = _burst_of(QuadMesh.new(), 2)
		_bolt_mesh.custom_aabb = AABB(Vector3(-1.0, -1.0, -1.0), Vector3(2.0, 2.0, 5.0))
	var sheet := MeshInstance3D.new()
	sheet.mesh = _bolt_mesh
	sheet.material_override = _material(BOLT_SHADER)
	sheet.material_override.render_priority = 3
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return sheet


static func arc_material(layer: int) -> ShaderMaterial:
	var material := _material(ARC_SHADER, layer)
	material.render_priority = layer
	return material


static func trail_material() -> ShaderMaterial:
	return _material(TRAIL_SHADER)


## The place of a box whose x and z are a picture on the ground, with +z along `ahead`.
static func ground_place(
	point: Vector3, normal: Vector3, ahead: Vector3, reach: float, depth: float
) -> Transform3D:
	var forward := ahead.slide(normal)
	if forward.length_squared() < 1e-4:
		forward = Vector3.RIGHT.slide(normal)
	forward = forward.normalized()
	return Transform3D(Basis(normal.cross(forward) * reach, normal * depth, forward * reach), point)


## 0 near, 1 far, and 2 too far for all but the largest shapes.
func detail_at(point: Vector3) -> int:
	var away := seen_distance(point)
	return 0 if away < DETAIL_RANGE else 1 if away < SHAPE_RANGE else 2


## Metres to the eye; a scope brings a place closer.
func seen_distance(point: Vector3) -> float:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return 0.0
	return camera.global_position.distance_to(point) * minf(tan(deg_to_rad(camera.fov * 0.5)) / 0.7, 1.0)


## A size that is at least this share of the distance, for what must be seen from anywhere.
func grown(point: Vector3, size: float, share: float) -> float:
	return maxf(size, seen_distance(point) * maxf(share, LEAST_SHARE))


## How a direction in the world lies on the screen.
func turn_of(along: Vector3) -> float:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return 0.0
	var seen := Vector2(along.dot(camera.global_basis.x), along.dot(camera.global_basis.y))
	# What runs towards the eye has no way on the screen, and gets the slant of the house style.
	return seen.angle() if seen.length() > FORESHORTENED * along.length() else SLANT


## Pictures that are playing now, for tests and measurements.
func playing() -> int:
	var count := _busy.size()
	count += _arcs.filter(func(one: SwingArc) -> bool: return one.is_busy).size()
	count += _lights.filter(func(one: OmniLight3D) -> bool: return one.visible).size()
	return count + _casings.filter(func(one: Casing) -> bool: return one.left > 0.0).size()


## The most that can ever play at once.
func room() -> int:
	var count := ARC_COUNT + LIGHT_COUNT + CASING_COUNT
	for pool: Array in _pools.values():
		count += pool.size()
	return count


## Draws each kind once, too small to see, so that no shader is built in the middle of a fight.
func warm_up(place: Vector3) -> void:
	var tone := EffectPalette.tone(&"plain")
	for kind: Shape in [Shape.BURST, Shape.CUT, Shape.RING, Shape.GLINT]:
		shape(kind, place, tone, 0.61, 0.1)
		(_pools[&"shape%d" % kind][posmod(_next[&"shape%d" % kind] - 1, SHAPE_COUNTS[kind])] as Slot).sheet.scale = Vector3.ONE * 0.002
	tracer(place, place + Vector3.UP * 0.06, tone, 0.002, 0.1)
	fire(place, Vector3.UP, tone, 0.002, 0, 0.1)
	for piece: Piece in Piece.values():
		shards(piece, place, Vector3.UP, tone, 1, 0.01, 0.002, 0.1)
	puffs(place, Vector3.UP, tone, 1, 0.01, 0.002, 0.1)
	for kind in GROUND_COUNTS:
		ground(kind, place, Vector3.UP, tone, 0.002, 0.1)
	spires(place, tone, 0.002, 0.002, 0.1)
	light(place, tone, 0.01, 0.1, 0.1)
	var line := PackedVector3Array()
	var tips := PackedVector3Array()
	for step in range(5):
		line.append(place + Vector3.RIGHT * step * 0.002)
		tips.append(line[step] + Vector3.UP * 0.002)
	arc(line, tips, 1.0, tone, 0.05, 0.1, 1.0)
	var shot := bolt()
	add_child(shot)
	shot.global_position = place
	shot.scale = Vector3.ONE * 0.002
	tone.give(shot)
	get_tree().create_timer(0.1).timeout.connect(shot.queue_free)


# --- The pools --------------------------------------------------------------------


func _process(delta: float) -> void:
	var index := 0
	while index < _busy.size():
		var slot := _busy[index]
		slot.clock += delta
		if slot.clock >= slot.seconds:
			slot.is_busy = false
			slot.sheet.visible = false
			_busy[index] = _busy[-1]
			_busy.pop_back()
			continue
		if slot.clock >= 0.0:
			slot.sheet.visible = true
			slot.play.x = slot.clock / slot.seconds
			slot.sheet.set_instance_shader_parameter(&"play", slot.play)
		index += 1
	for lamp in range(LIGHT_COUNT):
		if _light_left[lamp] > 0.0:
			_light_left[lamp] -= delta
			var share := maxf(_light_left[lamp] / _light_seconds[lamp], 0.0)
			_lights[lamp].light_energy = _light_energy[lamp] * share * share
			_lights[lamp].visible = share > 0.0
	for one in _casings:
		if one.left > 0.0:
			_fly(one, delta)


func _fly(casing_: Casing, delta: float) -> void:
	casing_.left -= delta
	var sheet := casing_.sheet
	if casing_.left <= 0.0:
		sheet.visible = false
		return
	if casing_.speed == Vector3.ZERO:
		# It sinks away at the end instead of vanishing.
		if casing_.left < 0.25:
			sheet.global_position.y -= delta * 0.1
		return
	casing_.speed.y -= 9.8 * delta
	sheet.global_position += casing_.speed * delta
	sheet.rotation += casing_.spin * delta
	if sheet.global_position.y > casing_.floor_height:
		return
	sheet.global_position.y = casing_.floor_height
	if casing_.has_bounced:
		casing_.speed = Vector3.ZERO
		sheet.rotation = Vector3(0.0, sheet.rotation.y, PI * 0.5)
	else:
		casing_.has_bounced = true
		casing_.speed = Vector3(casing_.speed.x * 0.5, absf(casing_.speed.y) * 0.35, casing_.speed.z * 0.5)


func _take(name_: StringName, tone: EffectTone, seconds: float, delay: float) -> Slot:
	var pool := _pools[name_]
	var slot := pool[_next[name_]] as Slot
	_next[name_] = (_next[name_] + 1) % pool.size()
	if not slot.is_busy:
		slot.is_busy = true
		_busy.append(slot)
	slot.clock = -delay
	slot.seconds = maxf(seconds, 0.01)
	slot.play = Vector4(0.0, randf() * 20.0, 0.0, 0.0)
	slot.sheet.visible = delay <= 0.0
	slot.sheet.set_instance_shader_parameter(&"play", slot.play)
	tone.give(slot.sheet)
	return slot


func _fill(name_: StringName, count: int, mesh: Mesh, material: ShaderMaterial) -> void:
	var pool := []
	for _index in range(count):
		var slot := Slot.new()
		slot.sheet = _new_sheet(mesh, material)
		pool.append(slot)
	_pools[name_] = pool
	_next[name_] = 0


func _new_sheet(mesh: Mesh, material: ShaderMaterial) -> MeshInstance3D:
	var sheet := MeshInstance3D.new()
	sheet.mesh = mesh
	sheet.material_override = material
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sheet.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	sheet.visible = false
	add_child(sheet)
	return sheet


static func _material(shader: Shader, kind: int = -1) -> ShaderMaterial:
	var key := "%s%d" % [shader.resource_path, kind]
	if not _materials.has(key):
		var material := ShaderMaterial.new()
		material.shader = shader
		material.set_shader_parameter(&"wear_map", WEAR)
		if kind >= 0:
			material.set_shader_parameter(&"kind", kind)
		_materials[key] = material
	return _materials[key]


static func _give_flight(
	sheet: GeometryInstance3D, way: Vector3, spread: float, speed: float, drag: float, fall: float,
	seconds: float
) -> void:
	var along := way.normalized()
	sheet.set_instance_shader_parameter(&"flight_way", Vector4(along.x, along.y, along.z, spread))
	sheet.set_instance_shader_parameter(&"flight_pace", Vector4(speed, drag, fall, seconds))


static func _along(from: Vector3, to: Vector3, width: float) -> Transform3D:
	var way := to - from
	var across := way.cross(Vector3.UP if absf(way.normalized().y) < 0.95 else Vector3.RIGHT).normalized()
	return Transform3D(Basis(across * width, way, across.cross(way.normalized()) * width), (from + to) * 0.5)


# --- The meshes ----------------------------------------------------------------------


## Copies of one small mesh in one, each with its number from 0 to 1 in UV2.
static func _burst_of(one: Mesh, count: int) -> ArrayMesh:
	var arrays := one.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
	var order: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if order.is_empty():
		order = PackedInt32Array(range(points.size()))
	if uvs.is_empty():
		uvs.resize(points.size())
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for number in range(count):
		for index in order:
			tool.set_normal(normals[index])
			tool.set_uv(uvs[index])
			tool.set_uv2(Vector2((number + 0.5) / count, 0.0))
			tool.add_vertex(points[index])
	tool.index()
	var mesh := tool.commit()
	# The shader throws the pieces far from where they are made.
	mesh.custom_aabb = AABB(Vector3.ONE * -7.0, Vector3.ONE * 14.0)
	return mesh


## A thin crystal, one metre long, widest near its head.
static func _splinter() -> Mesh:
	return _crystal(0.55, -0.45, 0.16, 0.07)


static func _drop() -> Mesh:
	return _crystal(0.4, -0.3, -0.08, 0.2)


## Stands on its foot instead of around its middle.
static func _spire() -> Mesh:
	return _crystal(1.0, -0.05, 0.22, 1.0)


static func _tile() -> Mesh:
	return _faces([
		[Vector3(0, 0.45, 0), Vector3(-0.3, 0.05, 0), Vector3(0.3, 0.05, 0)],
		[Vector3(0, -0.3, 0), Vector3(0.3, 0.05, 0), Vector3(-0.3, 0.05, 0)],
	])


## A leaf that is folded along its middle.
static func _petal() -> Mesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side: float in [-1.0, 1.0]:
		var corners: Array[Vector3] = [Vector3(0, -0.5, 0), Vector3(0, 0.36, 0), Vector3(side * 0.34, 0.12, 0.16)]
		tool.set_normal((corners[1] - corners[0]).cross(corners[2] - corners[0]).normalized() * side)
		# No ink along the fold.
		for index in range(3):
			tool.set_uv([Vector2(0.4, 0.3), Vector2(0.6, 0.3), Vector2(0.0, 0.0)][index])
			tool.add_vertex(corners[index])
	return tool.commit()


static func _crystal(top: float, foot: float, waist: float, width: float) -> ArrayMesh:
	var faces := []
	for index in range(4):
		var from := Vector3(cos(TAU * index / 4) * width, waist, sin(TAU * index / 4) * width)
		var to := Vector3(cos(TAU * (index + 1) / 4) * width, waist, sin(TAU * (index + 1) / 4) * width)
		faces.append_array([[Vector3.UP * top, to, from], [Vector3.UP * foot, from, to]])
	return _faces(faces)


## Triangles that each know their edges, for the ink; see effect_inked in the shaders.
static func _faces(faces: Array) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for face: Array in faces:
		tool.set_normal(((face[1] as Vector3) - face[0]).cross((face[2] as Vector3) - face[0]).normalized() * -1.0)
		for index in range(3):
			tool.set_uv([Vector2(0.5, 1.0), Vector2(0.0, 0.0), Vector2(1.0, 0.0)][index])
			tool.add_vertex(face[index])
	return tool.commit()
