extends "res://tools/build_restyle.gd"
## Exchanges only the face of a finished character for the same face with every expression and
## mouth shape that tools/characters/restyle.py knows. Body, hair, cloth, clips, and textures stay.
##   python tools/characters/restyle.py maren --face
##   godot --headless --path . --script res://tools/build_face_shapes.gd -- maren
## "anime_girl" is the player character. Several names may be given at once.


func _initialize() -> void:
	var error := OK
	for character in OS.get_cmdline_user_args():
		if error == OK:
			error = _exchange(character)
	quit(0 if error == OK else 1)


func _exchange(character: String) -> Error:
	var face: Variant = JSON.parse_string(FileAccess.get_file_as_string(FACE_SOURCE % character))
	if not face is Array:
		push_error("Build the face of %s first." % character)
		return ERR_FILE_NOT_FOUND
	var path := (FOLDER % character) + character + ".scn"
	var root := (load(path) as PackedScene).instantiate()
	var skeleton := root.get_node(^"Skeleton3D") as Skeleton3D
	var head := skeleton.get_node(^"Face") as MeshInstance3D
	head.mesh = _face_mesh(face, head.mesh, _binds(skeleton, head.skin))
	if not root.has_node(^"FaceLife"):
		var life := Node.new()
		life.name = "FaceLife"
		life.set_script(load(FACE_LIFE))
		root.add_child(life)
		life.owner = root
	var packed := PackedScene.new()
	var error := packed.pack(root)
	if error == OK:
		error = ResourceSaver.save(packed, path, ResourceSaver.FLAG_COMPRESS)
	print("%s: %d shapes, %s" % [character, head.mesh.get_blend_shape_count(), error_string(error)])
	root.free()
	return error


## The face keeps the materials that it wears.
func _repainted(source: ShaderMaterial) -> ShaderMaterial:
	return source
