class_name TreeColliders
extends Node3D
## Gives instanced trees solid trunks: one static body per map cell, built on load.

const CELL_SIZE := 64.0

## Trunk foot in x, y, z and the tree's scale in w.
@export var trunks: PackedVector4Array
@export_range(0.05, 2.0, 0.01) var trunk_radius: float = 0.3
@export_range(1.0, 20.0, 0.1) var trunk_height: float = 4.0


func _ready() -> void:
	var bodies := {}
	var shapes := {}
	for trunk in trunks:
		# A few sizes are enough, and shared shapes stay cheap.
		var size := snappedf(trunk.w, 0.25)
		if not shapes.has(size):
			var cylinder := CylinderShape3D.new()
			cylinder.radius = trunk_radius * size
			cylinder.height = trunk_height * size
			shapes[size] = cylinder
		var cell := Vector2i(floori(trunk.x / CELL_SIZE), floori(trunk.z / CELL_SIZE))
		if not bodies.has(cell):
			bodies[cell] = StaticBody3D.new()
		var body: StaticBody3D = bodies[cell]
		var owner_id := body.create_shape_owner(body)
		body.shape_owner_add_shape(owner_id, shapes[size])
		body.shape_owner_set_transform(owner_id, Transform3D(
			Basis.IDENTITY, Vector3(trunk.x, trunk.y + trunk_height * size * 0.45, trunk.z)
		))
	# Adding complete bodies avoids rebuilding a body's shape for every trunk.
	for body: StaticBody3D in bodies.values():
		add_child(body)
