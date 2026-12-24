class_name WildlifeSwarm
extends MultiMeshInstance3D
## A group of birds or fish of one kind, drawn as one mesh. Behaviours fill in where each
## animal is and how it holds itself, and the shader bends the bodies.

## Floats per animal: a transform, a colour, and a pose.
const STRIDE := 20
## Animals beyond this distance move in fewer, longer steps.
const NEAR := 26.0

var species: StringName
var random := RandomNumberGenerator.new()
var wildlife: Wildlife

var _buffer := PackedFloat32Array()
var _saved_time: float = 0.0


func setup(kind: StringName, count: int, home: Vector3, owner_node: Wildlife) -> void:
	species = kind
	wildlife = owner_node
	random.seed = owner_node.random.randi()
	name = "%s%d" % [String(kind).to_pascal_case(), get_instance_id()]
	top_level = true
	position = home
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.use_custom_data = true
	multimesh.mesh = Wildlife.mesh_of(kind)
	multimesh.instance_count = count
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_buffer.resize(count * STRIDE)


func count() -> int:
	return multimesh.instance_count


## The time to move by now, or 0 while a far group saves up its frames.
func due_time(delta: float) -> float:
	_saved_time += delta
	var away := wildlife.eye.distance_to(center())
	var wait := 0.0 if away < NEAR else (0.03 if away < NEAR * 2.0 else 0.06)
	if _saved_time < wait:
		return 0.0
	var due := minf(_saved_time, 0.1)
	_saved_time = 0.0
	return due


## The middle of the group, for distances. Behaviours that travel override it.
func center() -> Vector3:
	return global_position


func place(index: int, basis_now: Basis, at: Vector3, coat: int, pose: Color) -> void:
	var from := index * STRIDE
	var here := at - position
	_buffer[from] = basis_now.x.x
	_buffer[from + 1] = basis_now.y.x
	_buffer[from + 2] = basis_now.z.x
	_buffer[from + 3] = here.x
	_buffer[from + 4] = basis_now.x.y
	_buffer[from + 5] = basis_now.y.y
	_buffer[from + 6] = basis_now.z.y
	_buffer[from + 7] = here.y
	_buffer[from + 8] = basis_now.x.z
	_buffer[from + 9] = basis_now.y.z
	_buffer[from + 10] = basis_now.z.z
	_buffer[from + 11] = here.z
	_buffer[from + 12] = coat / 8.0
	_buffer[from + 16] = pose.r
	_buffer[from + 17] = pose.g
	_buffer[from + 18] = pose.b
	_buffer[from + 19] = pose.a


func show_all() -> void:
	multimesh.buffer = _buffer


## Where animal number `index` is, for tests and sounds.
func animal_position(index: int) -> Vector3:
	var from := index * STRIDE
	return position + Vector3(_buffer[from + 3], _buffer[from + 7], _buffer[from + 11])
