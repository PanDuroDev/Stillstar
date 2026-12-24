extends "res://tools/build_restyle.gd"
## Builds the common enemy soldier. It has the skeleton and clips of the player character, but one
## mesh of two surfaces with lighter versions for the distance, so that many can stand in a scene.
##   blender --background --factory-startup --python tools/characters/restyle_trooper.py
##   godot --headless --path . --script res://tools/build_trooper.gd -- --texture
##   godot --headless --path . --import
##   godot --headless --path . --script res://tools/build_trooper.gd

const TROOPER := "trooper"
const LIGHT := Color("ff3326")
## Parts of the player character that a closed suit hides.
const LEFT_OUT: Array[NodePath] = [^"Face", ^"Hair", ^"SpringBones", ^"CoatCloth"]
const WORN: Array[String] = ["Outfit", "Glow"]
const MERGE_ANGLE := 40.0


func _initialize() -> void:
	_paint = FOLDER % TROOPER + "textures/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_paint))
	var outfit: Variant = JSON.parse_string(FileAccess.get_file_as_string(OUTFIT_SOURCE % TROOPER))
	if not outfit is Dictionary:
		push_error("Run tools/characters/restyle_trooper.py in Blender first.")
		quit(1)
		return
	var texture_only := OS.get_cmdline_user_args().has("--texture")
	var error := _save_texture(_columns(outfit["colors"]), _paint + "Outfit.png") if texture_only else _assemble(outfit)
	print(TROOPER, ": ", error_string(error))
	quit(0 if error == OK else 1)


func _columns(colors: Array) -> Image:
	var image := Image.create(colors.size() * CELL, HEIGHT, false, Image.FORMAT_RGB8)
	for index in range(colors.size()):
		for y in range(HEIGHT):
			var tone := Color(colors[index][0]).lerp(Color(colors[index][1]), float(y) / (HEIGHT - 1))
			image.fill_rect(Rect2i(index * CELL, y, CELL, 1), tone)
	return image


func _assemble(outfit: Dictionary) -> Error:
	var root := (load(CHARACTER) as PackedScene).instantiate()
	root.name = "Trooper"
	var skeleton := root.get_node(^"Skeleton3D") as Skeleton3D
	for path in LEFT_OUT:
		skeleton.get_node(path).free()
	var body := skeleton.get_node(^"Body") as MeshInstance3D
	body.skin = body.skin.duplicate() as Skin
	var binds := _binds(skeleton, body.skin)
	var importer := ImporterMesh.new()
	for surface_name in WORN:
		var surface: Dictionary = outfit["surfaces"][surface_name]
		if not _bind_all(skeleton, body.skin, binds, surface["weights"]):
			return ERR_INVALID_DATA
		var material: Material = _light() if surface_name == "Glow" else _suit(_find_material(body.mesh, "Outfit"))
		importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, _arrays(surface, binds), [], {}, material, surface_name)
	importer.generate_lods(MERGE_ANGLE, 0.0, [])
	for surface in range(importer.get_surface_count()):
		var sizes := []
		for level in range(importer.get_surface_lod_count(surface)):
			@warning_ignore("integer_division")
			sizes.append(importer.get_surface_lod_indices(surface, level).size() / 3)
		print("Lighter versions of ", importer.get_surface_name(surface), ": ", sizes)
	body.mesh = importer.get_mesh()

	var packed := PackedScene.new()
	var error := packed.pack(root)
	if error == OK:
		error = ResourceSaver.save(packed, FOLDER % TROOPER + TROOPER + ".scn", ResourceSaver.FLAG_COMPRESS)
	root.free()
	return error


func _suit(source: ShaderMaterial) -> ShaderMaterial:
	var material := source.duplicate() as ShaderMaterial
	material.set_shader_parameter("albedo_texture", load(_paint + "Outfit.png"))
	return material


func _light() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color.BLACK
	material.metallic_specular = 0.0
	material.emission_enabled = true
	material.emission = LIGHT
	material.emission_energy_multiplier = GLOW_ENERGY
	return material
