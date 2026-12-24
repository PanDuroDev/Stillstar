extends "res://tools/dress_character.gd"
## Builds another character from the player character: the same body, skeleton, hair, and clips,
## with its own colors, clothes, and face. The names are the keys of LOOKS; maren is the default. The player character itself is only read.
##   blender --background --factory-startup --python tools/characters/restyle_outfit.py (enemies: restyle_enemies.py)
##   python tools/characters/restyle.py maren
##   godot --headless --path . --script res://tools/build_restyle.gd -- --name=maren --texture
##   godot --headless --path . --import
##   godot --headless --path . --script res://tools/build_restyle.gd -- --name=maren

const FACE_SOURCE := "res://.asset_cache/character/%s_face.json"
const OUTFIT_SOURCE := "res://.asset_cache/character/%s_outfit.json"
const FOLDER := "res://assets/characters/%s/"
const LONG_HAIR := 1.3
const BEFORE_TIPS := 0.85
const FACE_LIFE := "res://scripts/characters/face_life.gd"
## Texture of the player character -> the new one.
const REPAINTED := {
	"Hair_00_white": "Hair", "HairBack_00_white": "HairBack", "FaceBrow_00_white": "Brow",
	"EyeIris_00": "Iris", "FaceEyeline_00": "Eyeline", "Face_00": "Face",
}
## Shade, shine, and outline of the hair, and the light of a mask.
const LOOKS := {
	"maren": [Color(0.55, 0.66, 0.86), Color(0.10, 0.22, 0.22), Color(0.05, 0.17, 0.25)],
	"vesk": [Color(0.62, 0.52, 0.70), Color(0.20, 0.14, 0.20), Color(0.06, 0.03, 0.07), Color("ff3326")],
	"noct": [Color(0.62, 0.58, 0.82), Color(0.14, 0.12, 0.20), Color(0.20, 0.15, 0.30), Color("a55cff")],
	"sovra": [Color(0.74, 0.70, 0.82), Color(0.16, 0.14, 0.12), Color(0.30, 0.24, 0.24), Color("ff2f4a")],
	"rook": [Color(0.66, 0.58, 0.70), Color(0.18, 0.14, 0.10), Color(0.08, 0.05, 0.04), Color("ff9d28")],
	"thorn": [Color(0.55, 0.66, 0.74), Color(0.12, 0.18, 0.12), Color(0.03, 0.09, 0.07), Color("ffe23c")],
	"cinder": [Color(0.78, 0.54, 0.62), Color(0.22, 0.12, 0.06), Color(0.26, 0.07, 0.04), Color("ff981e")],
	"mirage": [Color(0.64, 0.72, 0.92), Color(0.14, 0.18, 0.22), Color(0.10, 0.18, 0.28), Color("4cdcff")],
	"wisp": [Color(0.80, 0.60, 0.80), Color(0.20, 0.12, 0.16), Color(0.28, 0.07, 0.19), Color("ff58a6")],
}
const GLOW_ENERGY := 1.2

var _name: String = "maren"
var _paint: String


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--name="):
			_name = argument.trim_prefix("--name=")
	if not LOOKS.has(_name):
		push_error("No character named " + _name)
		quit(1)
		return
	_paint = FOLDER % _name + "textures/"
	var outfit: Variant = JSON.parse_string(FileAccess.get_file_as_string(OUTFIT_SOURCE % _name))
	var face: Variant = JSON.parse_string(FileAccess.get_file_as_string(FACE_SOURCE % _name))
	if not outfit is Dictionary or not face is Array:
		push_error("Build the outfit and the face of %s first." % _name)
		quit(1)
		return
	var error := (
		_paint_outfit(outfit) if OS.get_cmdline_user_args().has("--texture") else _restyle(outfit, face)
	)
	print(_name, ": ", error_string(error))
	quit(0 if error == OK else 1)


func _paint_outfit(outfit: Dictionary) -> Error:
	var colors: Array = outfit["colors"]
	var image := Image.create(colors.size() * CELL, HEIGHT, false, Image.FORMAT_RGB8)
	for index in range(colors.size()):
		for y in range(HEIGHT):
			var tone := Color(colors[index][0]).lerp(Color(colors[index][1]), float(y) / (HEIGHT - 1))
			image.fill_rect(Rect2i(index * CELL, y, CELL, 1), tone)
	var error := _save_texture(image, _paint + "Outfit.png")
	for texture: String in REPAINTED.values():
		if error == OK:
			error = _save_texture(Image.load_from_file(ProjectSettings.globalize_path(_paint + texture + ".png")), _paint + texture + ".png")
	return error


func _restyle(outfit: Dictionary, face: Array) -> Error:
	var root := (load(CHARACTER) as PackedScene).instantiate()
	root.name = _name.capitalize()
	var skeleton := root.get_node(^"Skeleton3D") as Skeleton3D
	var coat: Dictionary = outfit["coat"]
	for index in range(int(coat["columns"]), coat["points"].size()):
		@warning_ignore("integer_division")
		var bone_name := CoatCloth.bone_name(index / int(coat["columns"]), index % int(coat["columns"]))
		_add_bone(skeleton, bone_name, coat["points"][index])

	var body := skeleton.get_node(^"Body") as MeshInstance3D
	body.skin = body.skin.duplicate() as Skin
	var binds := _binds(skeleton, body.skin)
	for bone: String in binds:
		if bone.begins_with("Coat_"):
			var rest := skeleton.get_bone_global_rest(skeleton.find_bone(bone))
			body.skin.set_bind_pose(binds[bone], rest.affine_inverse())
	var mesh := ArrayMesh.new()
	for surface_name: String in outfit["surfaces"]:
		var surface: Dictionary = outfit["surfaces"][surface_name]
		if not _bind_all(skeleton, body.skin, binds, surface["weights"]):
			return ERR_INVALID_DATA
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays(surface, binds))
		mesh.surface_set_name(mesh.get_surface_count() - 1, surface_name)
		mesh.surface_set_material(mesh.get_surface_count() - 1, _glow() if surface_name == "Glow" else _repainted(_find_material(body.mesh, surface_name)))
	body.mesh = mesh

	var head := skeleton.get_node(^"Face") as MeshInstance3D
	head.skin = head.skin.duplicate() as Skin
	head.mesh = _face_mesh(face, head.mesh, _binds(skeleton, head.skin))
	var hair := skeleton.get_node(^"Hair") as MeshInstance3D
	hair.mesh = _hair_mesh(hair.mesh)
	_add_cloth(skeleton, coat, root)

	var life := Node.new()
	life.name = "FaceLife"
	life.set_script(load(FACE_LIFE))
	root.add_child(life)
	life.owner = root

	var packed := PackedScene.new()
	var error := packed.pack(root)
	if error == OK:
		error = ResourceSaver.save(packed, FOLDER % _name + _name + ".scn", ResourceSaver.FLAG_COMPRESS)
	root.free()
	return error


func _binds(skeleton: Skeleton3D, skin: Skin) -> Dictionary:
	var binds := {}
	for bind in range(skin.get_bind_count()):
		var bind_name := String(skin.get_bind_name(bind))
		if bind_name.is_empty():
			bind_name = skeleton.get_bone_name(skin.get_bind_bone(bind))
		binds[bind_name] = bind
	return binds


func _bind_all(skeleton: Skeleton3D, skin: Skin, binds: Dictionary, weights: Array) -> bool:
	for corner: Array in weights:
		for pair: Array in corner:
			if not binds.has(pair[0]):
				var index := skeleton.find_bone(pair[0])
				if index < 0:
					push_error("No bone named " + pair[0])
					return false
				binds[pair[0]] = skin.get_bind_count()
				skin.add_named_bind(pair[0], skeleton.get_bone_global_rest(index).affine_inverse())
	return true


func _find_material(mesh: Mesh, surface_name: String) -> ShaderMaterial:
	for surface in range(mesh.get_surface_count()):
		if (mesh as ArrayMesh).surface_get_name(surface) == surface_name:
			return mesh.surface_get_material(surface) as ShaderMaterial
	return null


func _glow() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color.BLACK
	material.metallic_specular = 0.0
	material.emission_enabled = true
	material.emission = LOOKS[_name][3]
	material.emission_energy_multiplier = GLOW_ENERGY
	return material


func _repainted(source: ShaderMaterial) -> ShaderMaterial:
	var texture := source.get_shader_parameter("albedo_texture") as Texture2D
	var old := texture.resource_path.get_file().get_basename()
	if old != "Outfit" and not REPAINTED.has(old):
		return source
	var material := source.duplicate() as ShaderMaterial
	material.set_shader_parameter("albedo_texture", load(_paint + String(REPAINTED.get(old, old)) + ".png"))
	if old.begins_with("Hair") or old.begins_with("FaceBrow"):
		material.set_shader_parameter("shade_color", LOOKS[_name][0])
	if old.begins_with("Hair"):
		material.set_shader_parameter("highlight_color", LOOKS[_name][1])
		var outline := source.next_pass.duplicate() as ShaderMaterial
		outline.set_shader_parameter("outline_color", LOOKS[_name][2])
		material.next_pass = outline
	return material


## Only the long strands end in coral: short ones stop higher up the texture.
func _hair_mesh(old: Mesh) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for surface in range(old.get_surface_count()):
		var arrays := old.surface_get_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		for index in range(points.size()):
			if points[index].y > LONG_HAIR:
				uvs[index].y = minf(uvs[index].y, BEFORE_TIPS)
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_name(surface, (old as ArrayMesh).surface_get_name(surface))
		mesh.surface_set_material(surface, _repainted(old.surface_get_material(surface)))
	return mesh


func _face_mesh(face: Array, old: Mesh, binds: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	mesh.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_NORMALIZED
	for shape: String in face[0]["shapes"]:
		mesh.add_blend_shape(shape)
	for part: Dictionary in face:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _vectors(part["points"])
		arrays[Mesh.ARRAY_NORMAL] = _vectors(part["normals"])
		var uvs := PackedVector2Array()
		for index in range(0, part["uvs"].size(), 2):
			uvs.append(Vector2(part["uvs"][index], part["uvs"][index + 1]))
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		var bones := PackedInt32Array()
		var weights := PackedFloat32Array()
		for vertex in range(part["bones"].size()):
			for slot in range(4):
				var weight: float = part["weights"][vertex][slot]
				bones.append(binds[part["bones"][vertex][slot]] if weight > 0.0 else 0)
				weights.append(weight)
		arrays[Mesh.ARRAY_BONES] = bones
		arrays[Mesh.ARRAY_WEIGHTS] = weights
		var faces := PackedInt32Array()
		for index in range(0, part["faces"].size(), 3):
			faces.append_array([int(part["faces"][index]), int(part["faces"][index + 2]), int(part["faces"][index + 1])])
		arrays[Mesh.ARRAY_INDEX] = faces
		var shapes: Array[Array] = []
		for shape: String in part["shapes"]:
			var moved := []
			moved.resize(Mesh.ARRAY_MAX)
			moved[Mesh.ARRAY_VERTEX] = _vectors(part["shapes"][shape])
			moved[Mesh.ARRAY_NORMAL] = arrays[Mesh.ARRAY_NORMAL]
			shapes.append(moved)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, shapes)
		mesh.surface_set_name(mesh.get_surface_count() - 1, part["name"])
		mesh.surface_set_material(mesh.get_surface_count() - 1, _repainted(_find_material(old, part["name"])))
	return mesh


func _vectors(values: Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	for index in range(0, values.size(), 3):
		out.append(Vector3(values[index], values[index + 1], values[index + 2]))
	return out
