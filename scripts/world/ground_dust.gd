class_name GroundDust
extends Node3D
## Throws up whatever the ground is made of. Every step, landing, dodge, slam, and bullet
## asks here, so all of them agree on the area. The emitters are made once and reused.

const GROUP := &"ground_dust"
## Emitters of the clouds, of each kind's bits, and of stone chips.
const PUFF_EMITTERS := 16
const BIT_EMITTERS := 6
const CHIP_EMITTERS := 8
const LEAF_EMITTERS := 10
## Particles in one burst, so a hail of bullets on one spot stays cheap.
const MOST_PUFFS := 26
const MOST_BITS := 40

var _recipes: Array[DustRecipe] = []
## The emitters that carry each mesh. Giving an emitter another mesh stalls the frame, so
## each keeps its own.
var _pools: Dictionary[Mesh, Array] = {}
var _next: Dictionary[Mesh, int] = {}
var _leaf_mesh: Mesh
var _swell := Curve.new()
var _shrink := Curve.new()
var _fade := Gradient.new()
var _puff_quad := QuadMesh.new()
var _chip_mesh: Mesh
var _white := Gradient.new()


## Finds the shared node, or adds one beside the running scene.
static func of(node: Node) -> GroundDust:
	var tree := node.get_tree()
	var found := tree.get_first_node_in_group(GROUP) as GroundDust
	if found == null:
		found = GroundDust.new()
		found.name = "GroundDust"
		found.add_to_group(GROUP)
		var home: Node = tree.current_scene if tree.current_scene != null else tree.root
		home.add_child(found)
	return found


func _ready() -> void:
	top_level = true
	_recipes = DustRecipe.all()
	_swell.add_point(Vector2(0.0, 0.35))
	_swell.add_point(Vector2(0.25, 0.9))
	_swell.add_point(Vector2(1.0, 1.0))
	_shrink.add_point(Vector2(0.0, 1.0))
	_shrink.add_point(Vector2(0.7, 0.9))
	_shrink.add_point(Vector2(1.0, 0.0))
	_fade.set_color(0, Color.WHITE)
	_fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	_white.set_color(0, Color(0.72, 0.72, 0.72))
	_white.set_color(1, Color.WHITE)
	var chip := PrismMesh.new()
	chip.size = Vector3(0.09, 0.06, 0.08)
	chip.left_to_right = 0.25
	chip.material = DustRecipe.solid_material()
	_chip_mesh = chip
	_fill_pool(_puff_quad, PUFF_EMITTERS)
	_fill_pool(_chip_mesh, CHIP_EMITTERS)
	_leaf_mesh = _recipes[GroundKind.Kind.GRASS].bit_mesh.duplicate() as Mesh
	_fill_pool(_leaf_mesh, LEAF_EMITTERS)
	for recipe in _recipes:
		_fill_pool(recipe.bit_mesh, BIT_EMITTERS)


func _fill_pool(mesh: Mesh, count: int) -> void:
	var pool: Array[CPUParticles3D] = []
	for _index in range(count):
		var emitter := CPUParticles3D.new()
		emitter.emitting = false
		emitter.one_shot = true
		emitter.explosiveness = 0.95
		emitter.lifetime_randomness = 0.4
		emitter.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		emitter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		emitter.mesh = mesh
		add_child(emitter)
		pool.append(emitter)
	_pools[mesh] = pool
	_next[mesh] = 0


## Shows every kind once, too small to see, so no shader is built in the middle of play.
func warm_up(place: Vector3) -> void:
	for recipe in _recipes:
		_throw_puffs(recipe, recipe.puff_color, place, Vector3.UP, Vector3.UP, 0.01, 1, 0.01)
		_throw_bits(recipe, place, Vector3.UP, 0.01, 1, 0.01)
	throw_chips(place, Vector3.UP, Color.GRAY, 0.01, 1, 0.01)


## Finds the ground below a point and stirs it. Returns false in the air and in water.
func stir_below(point: Vector3, way: Vector3, size: float, count: int, depth: float = 1.6) -> bool:
	var ground := GroundKind.below(self, point, depth)
	if ground.is_empty():
		return false
	return stir(ground["collider"], ground["position"], ground["normal"], way, size, count)


## Stirs a surface that is already known. `way` leans the cloud; `size` is about its radius
## in metres, and `count` the puffs of a plain kind.
func stir(
	collider: Object, point: Vector3, normal: Vector3, way: Vector3, size: float, count: int
) -> bool:
	if GroundKind.is_under_water(get_tree(), point):
		return false
	burst(GroundKind.of_surface(get_tree(), collider, point), point, normal, way, size, count)
	return true


func burst(
	kind: GroundKind.Kind, point: Vector3, normal: Vector3, way: Vector3, size: float, count: int
) -> void:
	var recipe := _recipes[kind]
	var along := way.normalized() if way.length_squared() > 0.001 else normal
	_throw_puffs(recipe, recipe.puff_color, point, normal, along, size, count)
	_throw_bits(recipe, point, along, size, count)


## Dust of a broken stone: it moves like the area's dust but carries the stone's colour.
func burst_stone(
	kind: GroundKind.Kind, point: Vector3, normal: Vector3, color: Color, size: float, count: int
) -> void:
	var recipe := _recipes[kind]
	var tone := recipe.puff_color.lerp(color.lightened(0.35), 0.55)
	_throw_puffs(recipe, tone, point, normal, normal, size, count)


## Splinters in a stone's own colour.
func throw_chips(
	point: Vector3, way: Vector3, color: Color, size: float, count: int, mesh_scale: float = 1.0
) -> void:
	var chips := _take(_chip_mesh, mini(count, MOST_BITS), 0.8)
	chips.emission_sphere_radius = 0.05 + size * 0.2
	chips.direction = way
	chips.spread = 48.0
	chips.initial_velocity_min = 2.0
	chips.initial_velocity_max = 4.0 + size * 2.0
	chips.damping_min = 0.0
	chips.damping_max = 0.5
	chips.gravity = Vector3.DOWN * 13.0
	chips.scale_amount_min = 0.5 * mesh_scale
	chips.scale_amount_max = (1.1 + size * 0.5) * mesh_scale
	chips.scale_amount_curve = _shrink
	chips.color = color
	chips.color_initial_ramp = _white
	chips.color_ramp = null
	# Solid pieces turn with their flight, which reads as tumbling.
	chips.set_particle_flag(CPUParticles3D.PARTICLE_FLAG_ALIGN_Y_TO_VELOCITY, true)
	_start(chips, point)


## Leaves shaken from a crown: they burst out of a ball and flutter down.
func throw_leaves(
	point: Vector3, radius: float, color: Color, count: int, mesh_scale: float = 1.0
) -> void:
	var leaves := _take(_leaf_mesh, mini(count, MOST_BITS), 2.4)
	leaves.emission_sphere_radius = radius
	leaves.direction = Vector3.UP
	leaves.spread = 180.0
	leaves.initial_velocity_min = 0.6
	leaves.initial_velocity_max = 3.4
	leaves.damping_min = 1.6
	leaves.damping_max = 2.6
	leaves.gravity = Vector3(0.6, -2.6, 0.4)
	leaves.scale_amount_min = 1.6 * mesh_scale
	leaves.scale_amount_max = 3.2 * mesh_scale
	leaves.scale_amount_curve = _shrink
	leaves.color = color
	leaves.color_initial_ramp = _white
	leaves.color_ramp = null
	leaves.set_particle_flag(CPUParticles3D.PARTICLE_FLAG_ALIGN_Y_TO_VELOCITY, true)
	_start(leaves, point)


## A cloud of one colour in the air, for things that are not ground.
func puff(point: Vector3, color: Color, size: float, count: int) -> void:
	_throw_puffs(_recipes[GroundKind.Kind.GRASS], color, point, Vector3.UP, Vector3.UP, size, count)


func _throw_puffs(
	recipe: DustRecipe, color: Color, point: Vector3, normal: Vector3, along: Vector3,
	size: float, count: int, mesh_scale: float = 1.0
) -> void:
	var amount := clampi(roundi(count * recipe.puff_count), 1, MOST_PUFFS)
	var puffs := _take(_puff_quad, amount, recipe.puff_life)
	puffs.material_override = recipe.puff_material
	puffs.emission_sphere_radius = size * 0.25
	puffs.direction = along
	puffs.spread = lerpf(75.0, 88.0, recipe.puff_flatness)
	puffs.initial_velocity_min = size * 1.5 * recipe.puff_speed
	puffs.initial_velocity_max = size * 3.6 * recipe.puff_speed
	puffs.damping_min = size * 3.6 * recipe.puff_speed
	puffs.damping_max = size * 5.5 * recipe.puff_speed
	puffs.gravity = recipe.puff_drift
	puffs.scale_amount_min = (0.22 + size * 0.26) * recipe.puff_size * mesh_scale
	puffs.scale_amount_max = (0.34 + size * 0.55) * recipe.puff_size * mesh_scale
	puffs.scale_amount_curve = _swell
	puffs.color = color
	puffs.color_initial_ramp = null
	puffs.color_ramp = _fade
	puffs.set_particle_flag(CPUParticles3D.PARTICLE_FLAG_ALIGN_Y_TO_VELOCITY, false)
	_start(puffs, point + normal * lerpf(size * 0.2, size * 0.08, recipe.puff_flatness))


func _throw_bits(
	recipe: DustRecipe, point: Vector3, along: Vector3, size: float, count: int, mesh_scale: float = 1.0
) -> void:
	var amount := clampi(roundi(count * recipe.bit_count), 1, MOST_BITS)
	var bits := _take(recipe.bit_mesh, amount, recipe.bit_life)
	bits.emission_sphere_radius = size * 0.35
	bits.direction = (along + Vector3.UP * 0.6).normalized()
	bits.spread = recipe.bit_spread
	bits.initial_velocity_min = (0.8 + size * 0.9) * recipe.bit_speed
	bits.initial_velocity_max = (1.6 + size * 2.4) * recipe.bit_speed
	bits.damping_min = recipe.bit_damping * 0.7
	bits.damping_max = recipe.bit_damping
	bits.gravity = recipe.bit_drift
	bits.scale_amount_min = 0.6 * recipe.bit_size * mesh_scale
	bits.scale_amount_max = (1.1 + size * 0.35) * recipe.bit_size * mesh_scale
	bits.scale_amount_curve = _shrink
	bits.color = Color.WHITE
	bits.color_initial_ramp = recipe.bit_colors
	bits.color_ramp = null
	bits.set_particle_flag(CPUParticles3D.PARTICLE_FLAG_ALIGN_Y_TO_VELOCITY, true)
	_start(bits, point + Vector3.UP * 0.05)


## The emitter of this mesh that has rested longest.
func _take(mesh: Mesh, amount: int, seconds: float) -> CPUParticles3D:
	var pool := _pools[mesh]
	var emitter := pool[_next[mesh]] as CPUParticles3D
	_next[mesh] = (_next[mesh] + 1) % pool.size()
	emitter.emitting = false
	if emitter.amount != amount:
		emitter.amount = amount
	emitter.lifetime = seconds
	return emitter


func _start(emitter: CPUParticles3D, point: Vector3) -> void:
	emitter.global_position = point
	emitter.restart()
