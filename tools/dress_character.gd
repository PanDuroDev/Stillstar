extends SceneTree
## Puts the outfit from tools/character_motion/outfit.py on the player character: replaces the
## body mesh, adds the coat tail's bones and the cloth that moves them, and turns the hair white.
## Safe to run again.
##   godot --headless --path . --script res://tools/dress_character.gd -- --texture
##   godot --headless --path . --import
##   godot --headless --path . --script res://tools/dress_character.gd

const OUTFIT := "res://.asset_cache/character/outfit.json"
const CHARACTER := "res://assets/characters/anime_girl/anime_girl.scn"
const TEXTURES := "res://assets/characters/anime_girl/textures/"
const TEXTURE := TEXTURES + "Outfit.png"
const TOON := "res://resources/shaders/anime_toon.gdshader"
const OUTLINE := "res://resources/shaders/anime_outline.gdshader"
const SHADE := Color(0.74, 0.7, 0.88)
## Texture of the original -> its darkest and lightest tone in white. The strands keep their
## own light and dark, or the hair would be one blank shape.
const WHITENED := {
	"Hair_00": ["b4aeca", "ffffff"], "HairBack_00": ["b4aeca", "ffffff"],
	"FaceBrow_00": ["8f88a8", "a9a3bd"],
}
const WHITE_SUFFIX := "_white"
const HAIR_SHADE := Color(0.72, 0.7, 0.88)
const HAIR_SHINE := Color(0.16, 0.15, 0.2)
const HAIR_OUTLINE := Color(0.27, 0.24, 0.36)
const CELL := 16
const HEIGHT := 128
const HIPS := CoatCloth.HIPS


func _initialize() -> void:
	var outfit: Variant = JSON.parse_string(FileAccess.get_file_as_string(OUTFIT))
	if not outfit is Dictionary:
		push_error("Run tools/character_motion/outfit.py in Blender first.")
		quit(1)
		return
	var error := (
		_paint_texture(outfit) if OS.get_cmdline_user_args().has("--texture") else _dress(outfit)
	)
	print("Outfit: ", error_string(error))
	quit(0 if error == OK else 1)


## One column for each color, from its lower tone to its upper one.
func _paint_texture(outfit: Dictionary) -> Error:
	var colors: Array = outfit["colors"]
	var image := Image.create(colors.size() * CELL, HEIGHT, false, Image.FORMAT_RGB8)
	for index in range(colors.size()):
		var top := Color(colors[index][0])
		var bottom := Color(colors[index][1])
		for y in range(HEIGHT):
			var tone := top.lerp(bottom, float(y) / (HEIGHT - 1))
			image.fill_rect(Rect2i(index * CELL, y, CELL, 1), tone)
	var error := _save_texture(image, TEXTURE)
	for source: String in WHITENED:
		if error == OK:
			error = _whiten(source)
	return error


func _whiten(source: String) -> Error:
	var image := Image.load_from_file(ProjectSettings.globalize_path(TEXTURES + source + ".png"))
	if image == null:
		return ERR_FILE_CANT_OPEN
	image.convert(Image.FORMAT_RGBA8)
	var darkest := 1.0
	var lightest := 0.0
	for y in range(image.get_height()):
		for x in range(image.get_width()):
			var tone := image.get_pixel(x, y)
			if tone.a > 0.5:
				darkest = minf(darkest, tone.get_luminance())
				lightest = maxf(lightest, tone.get_luminance())
	var dark := Color(WHITENED[source][0])
	var light := Color(WHITENED[source][1])
	for y in range(image.get_height()):
		for x in range(image.get_width()):
			var tone := image.get_pixel(x, y)
			var part := inverse_lerp(darkest, maxf(lightest, darkest + 0.01), tone.get_luminance())
			var white := dark.lerp(light, clampf(part, 0.0, 1.0))
			white.a = tone.a
			image.set_pixel(x, y, white)
	return _save_texture(image, TEXTURES + source + WHITE_SUFFIX + ".png")


func _save_texture(image: Image, path: String) -> Error:
	if not FileAccess.file_exists(path + ".import"):
		var settings := ConfigFile.new()
		settings.set_value("remap", "importer", "texture")
		settings.set_value("params", "compress/mode", 2)
		settings.set_value("params", "compress/high_quality", true)
		settings.set_value("params", "mipmaps/generate", true)
		settings.save(path + ".import")
	return image.save_png(path)


func _dress(outfit: Dictionary) -> Error:
	var root := (load(CHARACTER) as PackedScene).instantiate()
	var skeleton := root.get_node(^"Skeleton3D") as Skeleton3D
	var body := skeleton.get_node(^"Body") as MeshInstance3D
	var skin := body.skin.duplicate() as Skin
	var binds := {}
	for bind in range(skin.get_bind_count()):
		var bind_name := skin.get_bind_name(bind)
		if bind_name.is_empty():
			bind_name = skeleton.get_bone_name(skin.get_bind_bone(bind))
		binds[String(bind_name)] = bind
	var coat: Dictionary = outfit["coat"]
	for index in range(int(coat["columns"]), coat["points"].size()):
		@warning_ignore("integer_division")
		var bone_name := CoatCloth.bone_name(index / int(coat["columns"]), index % int(coat["columns"]))
		_add_bone(skeleton, bone_name, coat["points"][index])
	# Weights may name a bone that the old body mesh did not use.
	for surface: Dictionary in outfit["surfaces"].values():
		for corner: Array in surface["weights"]:
			for pair: Array in corner:
				if not binds.has(pair[0]):
					var index := skeleton.find_bone(pair[0])
					if index < 0:
						push_error("No bone named " + pair[0])
						return ERR_INVALID_DATA
					binds[pair[0]] = skin.get_bind_count()
					skin.add_named_bind(pair[0], skeleton.get_bone_global_rest(index).affine_inverse())

	var mesh := ArrayMesh.new()
	for surface_name: String in outfit["surfaces"]:
		mesh.add_surface_from_arrays(
			Mesh.PRIMITIVE_TRIANGLES, _arrays(outfit["surfaces"][surface_name], binds)
		)
		var surface := mesh.get_surface_count() - 1
		mesh.surface_set_name(surface, surface_name)
		mesh.surface_set_material(surface, _material(surface_name, body.mesh))
	body.mesh = mesh
	for part: MeshInstance3D in skeleton.find_children("*", "MeshInstance3D", false):
		_whiten_materials(part.mesh)
	body.skin = skin
	_add_cloth(skeleton, coat, root)

	var packed := PackedScene.new()
	var error := packed.pack(root)
	if error == OK:
		error = ResourceSaver.save(packed, CHARACTER, ResourceSaver.FLAG_COMPRESS)
	root.free()
	return error


func _add_bone(skeleton: Skeleton3D, bone_name: String, at: Array) -> void:
	var index := skeleton.find_bone(bone_name)
	if index < 0:
		index = skeleton.add_bone(bone_name)
	var parent := skeleton.find_bone(HIPS)
	skeleton.set_bone_parent(index, parent)
	var place := Transform3D(Basis.IDENTITY, Vector3(at[0], at[1], at[2]))
	skeleton.set_bone_rest(index, skeleton.get_bone_global_rest(parent).affine_inverse() * place)
	skeleton.reset_bone_pose(index)


func _arrays(surface: Dictionary, binds: Dictionary) -> Array:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var points: Array = surface["points"]
	var normals: Array = surface["normals"]
	var hulls: Array = surface["hulls"]
	var uvs: Array = surface["uvs"]
	for index in range(surface["weights"].size()):
		# Godot's front faces turn the other way round.
		var corner: int = index - index % 3 + [0, 2, 1][index % 3]
		var bones := PackedInt32Array([0, 0, 0, 0])
		var weights := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
		var pairs: Array = surface["weights"][corner]
		for slot in range(pairs.size()):
			bones[slot] = binds[pairs[slot][0]]
			weights[slot] = pairs[slot][1]
		tool.set_normal(
			Vector3(normals[corner * 3], normals[corner * 3 + 1], normals[corner * 3 + 2]).normalized()
		)
		tool.set_tangent(Plane(
			Vector3(hulls[corner * 3], hulls[corner * 3 + 1], hulls[corner * 3 + 2]).normalized(), 1.0
		))
		tool.set_uv(Vector2(uvs[corner * 2], uvs[corner * 2 + 1]))
		tool.set_bones(bones)
		tool.set_weights(weights)
		tool.add_vertex(Vector3(points[corner * 3], points[corner * 3 + 1], points[corner * 3 + 2]))
	tool.index()
	return tool.commit_to_arrays()


## Skin and hair keep their materials; the cloth gets its own.
func _material(surface_name: String, old: Mesh) -> Material:
	if surface_name != "Outfit":
		for surface in range(old.get_surface_count()):
			var texture := (
				(old.surface_get_material(surface) as ShaderMaterial).get_shader_parameter("albedo_texture")
				as Texture2D
			)
			var texture_name := texture.resource_path.get_file().get_basename().trim_suffix(WHITE_SUFFIX)
			if texture_name == surface_name.rsplit("_", true, 1)[0]:
				return old.surface_get_material(surface)
	var material := ShaderMaterial.new()
	material.shader = load(TOON)
	material.set_shader_parameter("albedo_texture", load(TEXTURE))
	material.set_shader_parameter("shade_color", SHADE)
	var outline := ShaderMaterial.new()
	outline.shader = load(OUTLINE)
	outline.set_shader_parameter("hull_from_tangent", true)
	material.next_pass = outline
	return material


func _whiten_materials(mesh: Mesh) -> void:
	for surface in range(mesh.get_surface_count()):
		var material := mesh.surface_get_material(surface) as ShaderMaterial
		var texture := material.get_shader_parameter("albedo_texture") as Texture2D
		var source := texture.resource_path.get_file().get_basename().trim_suffix(WHITE_SUFFIX)
		if not WHITENED.has(source):
			continue
		material.set_shader_parameter("albedo_texture", load(TEXTURES + source + WHITE_SUFFIX + ".png"))
		material.set_shader_parameter("shade_color", HAIR_SHADE)
		if source.begins_with("Hair"):
			material.set_shader_parameter("highlight_color", HAIR_SHINE)
			var outline := ShaderMaterial.new()
			outline.shader = load(OUTLINE)
			outline.set_shader_parameter("outline_color", HAIR_OUTLINE)
			material.next_pass = outline


func _add_cloth(skeleton: Skeleton3D, coat: Dictionary, root: Node) -> void:
	var cloth := skeleton.get_node_or_null(^"CoatCloth") as CoatCloth
	if cloth == null:
		cloth = CoatCloth.new()
		cloth.name = "CoatCloth"
		skeleton.add_child(cloth)
		cloth.owner = root
	var hips := skeleton.get_bone_global_rest(skeleton.find_bone(HIPS)).affine_inverse()
	cloth.columns = int(coat["columns"])
	var points := PackedVector3Array()
	for point: Array in coat["points"]:
		points.append(hips * Vector3(point[0], point[1], point[2]))
	cloth.rest_points = points
	var guard_bones := PackedStringArray()
	var guards := PackedVector4Array()
	for side: String in ["L", "R"]:
		for guard: Array in coat["guards"][side]:
			var bone := skeleton.get_bone_global_rest(skeleton.find_bone(guard[0])).affine_inverse()
			var at := bone * Vector3(guard[1], guard[2], guard[3])
			guard_bones.append(guard[0])
			guards.append(Vector4(at.x, at.y, at.z, guard[4]))
	cloth.guard_bones = guard_bones
	cloth.guards = guards
