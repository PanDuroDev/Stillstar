class_name TreeColliders
extends Node3D
## Gives instanced trees solid trunks: one static body per map cell. A cell is built when a
## body comes near and then stays, so a felled tree never turns solid again.

const CELL_SIZE := 64.0
## Cells this near to a walker, or to the camera, are built.
const REACH := 200.0
const PLAN_INTERVAL := 0.25
const GROUP := &"tree_colliders"

## Trunk foot in x, y, z and the tree's scale in w.
@export var trunks: PackedVector4Array
@export_range(0.05, 2.0, 0.01) var trunk_radius: float = 0.3
@export_range(1.0, 20.0, 0.1) var trunk_height: float = 4.0

## Trunks of the cells that are not built yet.
var _waiting: Dictionary[Vector2i, PackedInt32Array] = {}
var _shapes: Dictionary[float, CylinderShape3D] = {}
var _until_plan: float = 0.0


func _ready() -> void:
	add_to_group(GROUP)
	for index in range(trunks.size()):
		var cell := _cell_of(Vector3(trunks[index].x, 0.0, trunks[index].z))
		if not _waiting.has(cell):
			_waiting[cell] = PackedInt32Array()
		_waiting[cell].append(index)


static func _cell_of(place: Vector3) -> Vector2i:
	return Vector2i(floori(place.x / CELL_SIZE), floori(place.z / CELL_SIZE))


func _physics_process(delta: float) -> void:
	_until_plan -= delta
	if _until_plan > 0.0:
		return
	_until_plan = PLAN_INTERVAL
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		build_around(camera.global_position)
	for body: Node3D in get_tree().get_nodes_in_group(&"player"):
		build_around(body.global_position)


## Builds every cell that a circle touches.
func build_around(place: Vector3, reach: float = REACH) -> void:
	if _waiting.is_empty():
		return
	var span := Vector3(reach, 0.0, reach)
	var low := _cell_of(place - span)
	var high := _cell_of(place + span)
	for z in range(low.y, high.y + 1):
		for x in range(low.x, high.x + 1):
			if _waiting.has(Vector2i(x, z)):
				_build(Vector2i(x, z))


## Whether a trunk that has no body yet stands this near to a place.
func hides_trunk(place: Vector3, room: float) -> bool:
	var reach := Vector3(4.0, 0.0, 4.0)
	var low := _cell_of(place - reach)
	var high := _cell_of(place + reach)
	for z in range(low.y, high.y + 1):
		for x in range(low.x, high.x + 1):
			for index: int in _waiting.get(Vector2i(x, z), PackedInt32Array()):
				var trunk := trunks[index]
				if Vector2(trunk.x - place.x, trunk.z - place.z).length() < room + trunk_radius * trunk.w:
					return true
	return false


func _build(cell: Vector2i) -> void:
	var body := StaticBody3D.new()
	for index in _waiting[cell]:
		var trunk := trunks[index]
		# A few sizes are enough, and shared shapes stay cheap.
		var size := snappedf(trunk.w, 0.25)
		if not _shapes.has(size):
			var cylinder := CylinderShape3D.new()
			cylinder.radius = trunk_radius * size
			cylinder.height = trunk_height * size
			_shapes[size] = cylinder
		var owner_id := body.create_shape_owner(body)
		body.shape_owner_add_shape(owner_id, _shapes[size])
		body.shape_owner_set_transform(owner_id, Transform3D(
			Basis.IDENTITY, Vector3(trunk.x, trunk.y + trunk_height * size * 0.45, trunk.z)
		))
	_waiting.erase(cell)
	# Adding a complete body avoids rebuilding its shape for every trunk.
	add_child(body)
