extends SceneTree
## Builds the land beyond the end of the world: four meshes without collision, and the sea
## stacks off the west and south coasts. It needs far_height.f32 from tools/shape_land.py:
## godot --headless --path . --script res://tools/build_far_land.gd

const HEIGHTS := "res://.asset_cache/world/far_height.f32"
const FOLDER := "res://resources/world/far_land"
const SCENE := "res://scenes/world/far_land.tscn"
const SHADER := preload("res://resources/shaders/far_land.gdshader")
const SIDE := 8192.0
const CELL := 16.0
## The main terrain covers the ground to here; the far land begins a little under it.
const INNER := 2048.0
const OVERLAP := 32.0
const SEA_LEVEL := -6.0
## Sea floor deeper than this never shows.
const DEEP := SEA_LEVEL - 9.0
const STACK_GROUPS := 30
const STACK_SHAPES := ["rock_spire", "rock_outcrop", "rock_spire", "rock_boulder"]

var _heights: PackedFloat32Array
var _points: int


func _initialize() -> void:
	_heights = FileAccess.get_file_as_bytes(HEIGHTS).to_float32_array()
	_points = int(SIDE / CELL) + 1
	if _heights.size() != _points * _points:
		push_error("far_height.f32 is missing or old. Run tools/shape_land.py first.")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FOLDER))
	var scene := Node3D.new()
	scene.name = "FarLand"
	var paint := ShaderMaterial.new()
	paint.shader = SHADER
	for part: String in ["North", "South", "West", "East"]:
		var path := FOLDER.path_join(part.to_lower() + ".res")
		if ResourceSaver.save(_build(part), path, ResourceSaver.FLAG_COMPRESS) != OK:
			quit(1)
			return
		var land := MeshInstance3D.new()
		land.name = part
		land.mesh = load(path)
		land.material_override = paint
		land.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		scene.add_child(land)
		land.owner = scene
	_add_stacks(scene)
	var packed := PackedScene.new()
	packed.pack(scene)
	var error := ResourceSaver.save(packed, SCENE)
	print("Far land: ", error_string(error), ", ", scene.get_node(^"SeaStacks").get_child_count(), " sea stacks")
	scene.free()
	quit(error)


func _height(column: int, row: int) -> float:
	return _heights[clampi(row, 0, _points - 1) * _points + clampi(column, 0, _points - 1)]


func _height_at(x: float, z: float) -> float:
	return _height(roundi((x + SIDE * 0.5) / CELL), roundi((z + SIDE * 0.5) / CELL))


## Cells of the ring belong to the side they lie on; the corners go to north and south.
func _side_of(x: float, z: float) -> String:
	if maxf(absf(x), absf(z)) < INNER - OVERLAP:
		return ""
	if absf(z) >= INNER - OVERLAP:
		return "North" if z < 0.0 else "South"
	return "West" if x < 0.0 else "East"


func _build(part: String) -> ArrayMesh:
	var numbers := {}
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for row in range(_points - 1):
		for column in range(_points - 1):
			var middle := Vector2(column + 0.5, row + 0.5) * CELL - Vector2.ONE * SIDE * 0.5
			if _side_of(middle.x, middle.y) != part:
				continue
			var corners: Array[Vector2i] = [
				Vector2i(column, row), Vector2i(column + 1, row), Vector2i(column + 1, row + 1), Vector2i(column, row + 1),
			]
			if corners.all(func(at: Vector2i) -> bool: return _height(at.x, at.y) < DEEP):
				continue
			var four := PackedInt32Array()
			for at in corners:
				if not numbers.has(at):
					numbers[at] = vertices.size()
					vertices.append(Vector3(at.x * CELL - SIDE * 0.5, _height(at.x, at.y), at.y * CELL - SIDE * 0.5))
					normals.append(Vector3(
						_height(at.x - 1, at.y) - _height(at.x + 1, at.y), CELL * 2.0, _height(at.x, at.y - 1) - _height(at.x, at.y + 1)
					).normalized())
				four.append(numbers[at])
			indices.append_array([four[0], four[1], four[2], four[0], four[2], four[3]])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	print(part, " triangles ", indices.size() / 3)
	return mesh


## Groups of tall rocks in the sea beyond the border, one large with smaller ones beside it.
func _add_stacks(scene: Node3D) -> void:
	var parent := Node3D.new()
	parent.name = "SeaStacks"
	scene.add_child(parent)
	parent.owner = scene
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var border := LandscapeBuilder.BORDER
	var spots: Array[Vector2] = []
	for _attempt in range(4000):
		if spots.size() == STACK_GROUPS:
			break
		var from := rng.randi_range(0, border.size() - 1)
		var on := border[from].lerp(border[(from + 1) % border.size()], rng.randf())
		var spot := on + on.normalized() * rng.randf_range(110.0, 800.0)
		var is_open := true
		for step in range(12):
			var side := spot + Vector2.from_angle(TAU * step / 12.0) * 48.0
			is_open = is_open and maxf(absf(side.x), absf(side.y)) > INNER + 8.0 and _height_at(side.x, side.y) < SEA_LEVEL - 3.0
		if is_open and spots.all(func(other: Vector2) -> bool: return other.distance_to(spot) > 210.0):
			spots.append(spot)
	for spot in spots:
		var tall := rng.randf_range(9.0, 24.0)
		for index in range(rng.randi_range(2, 5)):
			var size := tall * (1.0 if index == 0 else rng.randf_range(0.2, 0.55))
			var shape: String = STACK_SHAPES[index % STACK_SHAPES.size()]
			var rock := MeshInstance3D.new()
			rock.name = "Stack%d_%d" % [spots.find(spot), index]
			rock.mesh = load("res://assets/vegetation/generated/%s_mesh.res" % shape)
			rock.material_override = load("res://assets/vegetation/generated/rock_meadow_material.tres")
			rock.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var away := Vector2.from_angle(rng.randf() * TAU) * (0.0 if index == 0 else tall * rng.randf_range(1.0, 2.6))
			var wide := size * rng.randf_range(0.8, 1.2)
			rock.transform = Transform3D(
				Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(wide, size * 1.15, wide)),
				Vector3(spot.x + away.x, SEA_LEVEL - size * 0.35, spot.y + away.y)
			)
			parent.add_child(rock)
			rock.owner = scene
