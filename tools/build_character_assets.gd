extends SceneTree
## Builds the anime player character from its cached VRM 1.0 source: cel-shaded
## materials, spring-bone hair, and the Quaternius animations fitted to its skeleton.
## Run after tools/fetch_free_assets.py --only character:
##   godot --headless --path . --script res://tools/build_character_assets.gd -- --textures
##   godot --headless --path . --import
##   godot --headless --path . --script res://tools/build_character_assets.gd

const MODEL := "res://.asset_cache/character/VRM1_Constraint_Twist_Sample.vrm"
const MOTION := "res://.asset_cache/character/AnimationLibrary_Godot_Standard.gltf"
const OUTPUT := "res://assets/characters/anime_girl"
const TOON := "res://resources/shaders/anime_toon.gdshader"
const OUTLINE := "res://resources/shaders/anime_outline.gdshader"
const FRAME_RATE := 30.0
const HAIR_STIFFNESS := 4.0
const HAIR_GRAVITY := 40.0
## The shirt widens downwards, between these heights, so bending keeps the shorts under it.
const SHIRT_FLARE := 0.025
const SHIRT_FLARE_START := 1.25
const SHIRT_FLARE_END := 1.0

## Output name -> source name.
const ANIMATIONS := {
	"Idle": "Idle_Loop", "Walk": "Walk_Loop", "Jog_Fwd": "Jog_Fwd_Loop", "Sprint": "Sprint_Loop",
	"Crouch_Idle": "Crouch_Idle_Loop", "Crouch_Fwd": "Crouch_Fwd_Loop",
	"Jump": "Jump_Loop", "Jump_Land": "Jump_Land",
	"Swim_Fwd": "Swim_Fwd_Loop", "Swim_Idle": "Swim_Idle_Loop",
}
## Character bone -> animation bone; SIDE expands to L and R.
const BONES := {
	"J_Bip_C_Hips": "DEF-hips", "J_Bip_C_Spine": "DEF-spine.001", "J_Bip_C_Chest": "DEF-spine.002",
	"J_Bip_C_UpperChest": "DEF-spine.003", "J_Bip_C_Neck": "DEF-neck", "J_Bip_C_Head": "DEF-head",
	"J_Bip_SIDE_Shoulder": "DEF-shoulder.SIDE", "J_Bip_SIDE_UpperArm": "DEF-upper_arm.SIDE",
	"J_Bip_SIDE_LowerArm": "DEF-forearm.SIDE", "J_Bip_SIDE_Hand": "DEF-hand.SIDE",
	"J_Bip_SIDE_UpperLeg": "DEF-thigh.SIDE", "J_Bip_SIDE_LowerLeg": "DEF-shin.SIDE",
	"J_Bip_SIDE_Foot": "DEF-foot.SIDE", "J_Bip_SIDE_ToeBase": "DEF-toe.SIDE",
}
const FINGERS := {
	"Thumb": "thumb", "Index": "f_index", "Middle": "f_middle", "Ring": "f_ring", "Little": "f_pinky",
}
const AXES := {
	"X": Vector3.RIGHT, "Y": Vector3.UP, "Z": Vector3.BACK,
	"PositiveX": Vector3.RIGHT, "PositiveY": Vector3.UP, "PositiveZ": Vector3.BACK,
	"NegativeX": Vector3.LEFT, "NegativeY": Vector3.DOWN, "NegativeZ": Vector3.FORWARD,
}

var _json: Dictionary


func _initialize() -> void:
	var state := GLTFState.new()
	var model := _load_model(MODEL, state)
	if model == null:
		quit(1)
		return
	_json = state.json
	var error := OK
	if OS.get_cmdline_user_args().has("--textures"):
		error = _write_textures()
	else:
		error = _build(model)
	model.free()
	quit(0 if error == OK else 1)


func _load_model(path: String, state: GLTFState) -> Node:
	var document := GLTFDocument.new()
	if document.append_from_file(path, state) != OK:
		push_error("Run tools/fetch_free_assets.py --only character first; cannot read " + path)
		return null
	return document.generate_scene(state)


func _texture_path(texture_index: int) -> String:
	var image: Dictionary = _json["images"][int(_json["textures"][texture_index]["source"])]
	return "%s/textures/%s.png" % [OUTPUT, image["name"]]


func _write_textures() -> Error:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT + "/textures"))
	var bytes := FileAccess.get_file_as_bytes(MODEL)
	var binary_start := 20 + bytes.decode_u32(12) + 8
	for material: Dictionary in _json["materials"]:
		var textures := [material["pbrMetallicRoughness"]["baseColorTexture"]["index"]]
		if material.has("emissiveTexture"):
			textures.append(material["emissiveTexture"]["index"])
		for texture: int in textures:
			var image: Dictionary = _json["images"][int(_json["textures"][texture]["source"])]
			var view: Dictionary = _json["bufferViews"][int(image["bufferView"])]
			var start := binary_start + int(view.get("byteOffset", 0))
			var path := _texture_path(texture)
			var file := FileAccess.open(path, FileAccess.WRITE)
			if file == null:
				return FileAccess.get_open_error()
			file.store_buffer(bytes.slice(start, start + int(view["byteLength"])))
			if not FileAccess.file_exists(path + ".import"):
				var settings := ConfigFile.new()
				settings.set_value("remap", "importer", "texture")
				settings.set_value("params", "compress/mode", 2)
				settings.set_value("params", "compress/high_quality", true)
				settings.set_value("params", "mipmaps/generate", true)
				settings.save(path + ".import")
	return OK


func _build(model: Node) -> Error:
	var skeleton := model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var root := Node3D.new()
	root.name = "AnimeGirl"
	var body := Skeleton3D.new()
	body.name = "Skeleton3D"
	for bone in range(skeleton.get_bone_count()):
		body.add_bone(skeleton.get_bone_name(bone))
		body.set_bone_parent(bone, skeleton.get_bone_parent(bone))
		body.set_bone_rest(bone, skeleton.get_bone_rest(bone))
	body.reset_bone_poses()
	root.add_child(body)
	body.owner = root

	var materials := _create_materials()
	for source: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var instance := MeshInstance3D.new()
		instance.name = source.name
		instance.mesh = _rebuild_mesh(source.mesh, materials)
		instance.skin = source.skin
		body.add_child(instance)
		instance.owner = root
		instance.skeleton = ^".."
	_add_springs(body, root)

	var library := _fit_animations(body)
	if library == null:
		root.free()
		return FAILED
	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	player.add_animation_library(&"", library)
	root.add_child(player)
	player.owner = root

	root.set_meta("license", "VRM Public License 1.0, (c) 2022 pixiv Inc., modified; see LICENSE.txt")
	var packed := PackedScene.new()
	var error := packed.pack(root)
	if error == OK:
		error = ResourceSaver.save(packed, OUTPUT + "/anime_girl.scn", ResourceSaver.FLAG_COMPRESS)
	root.free()
	print("Character build: ", error_string(error))
	return error


func _create_materials() -> Dictionary:
	var materials := {}
	var outline := ShaderMaterial.new()
	outline.shader = load(OUTLINE)
	for source: Dictionary in _json["materials"]:
		var toon: Dictionary = source["extensions"]["VRMC_materials_mtoon"]
		var material := ShaderMaterial.new()
		material.shader = load(TOON)
		material.set_shader_parameter(
			"albedo_texture",
			load(_texture_path(source["pbrMetallicRoughness"]["baseColorTexture"]["index"]))
		)
		material.set_shader_parameter("shade_color", _linear_color(toon["shadeColorFactor"]))
		if source.has("emissiveTexture"):
			material.set_shader_parameter(
				"highlight_texture", load(_texture_path(source["emissiveTexture"]["index"]))
			)
			material.set_shader_parameter("highlight_color", _linear_color(source["emissiveFactor"]))
		if toon.get("outlineWidthMode", "none") != "none":
			material.next_pass = outline
		materials[source["name"]] = material
	return materials


func _linear_color(values: Array) -> Color:
	return Color(values[0], values[1], values[2]).linear_to_srgb()


## Drops the unused facial morphs, tangents, and vertices shared between surfaces.
func _rebuild_mesh(source: Mesh, materials: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for surface in range(source.get_surface_count()):
		var arrays := source.surface_get_arrays(surface)
		arrays[Mesh.ARRAY_TANGENT] = null
		var material_name := source.surface_get_material(surface).resource_name
		if material_name.begins_with("Tops"):
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			for index in range(vertices.size()):
				var flare := smoothstep(SHIRT_FLARE_START, SHIRT_FLARE_END, vertices[index].y)
				var outwards := Vector3(normals[index].x, 0.0, normals[index].z)
				vertices[index] += outwards * SHIRT_FLARE * flare
			arrays[Mesh.ARRAY_VERTEX] = vertices
		var tool := SurfaceTool.new()
		tool.create_from_arrays(arrays)
		tool.deindex()
		tool.index()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, tool.commit_to_arrays())
		mesh.surface_set_name(surface, material_name)
		mesh.surface_set_material(surface, materials[material_name])
	return mesh


func _node_name(index: int) -> String:
	return _json["nodes"][index]["name"]


func _vector(values: Array) -> Vector3:
	return Vector3(values[0], values[1], values[2])


func _add_springs(skeleton: Skeleton3D, root: Node) -> void:
	var data: Dictionary = _json["extensions"]["VRMC_springBone"]
	var simulator := SpringBoneSimulator3D.new()
	simulator.name = "SpringBones"
	skeleton.add_child(simulator)
	simulator.owner = root
	simulator.setting_count = data["springs"].size()
	for index in range(data["springs"].size()):
		var joints: Array = data["springs"][index]["joints"]
		var first: Dictionary = joints[0]
		simulator.set_root_bone_name(index, _node_name(int(first["node"])))
		simulator.set_end_bone_name(index, _node_name(int(joints[-1]["node"])))
		simulator.set_radius(index, first["hitRadius"])
		var gravity: float = first.get("gravityPower", 0.0)
		var is_hair: bool = data["springs"][index]["name"] == "Hair"
		# The source is tuned for standing avatars; at sprint speed its hair would fly level.
		simulator.set_stiffness(index, first["stiffness"] * (HAIR_STIFFNESS if is_hair else 1.0))
		simulator.set_drag(index, first["dragForce"])
		simulator.set_gravity(index, gravity * HAIR_GRAVITY if is_hair else gravity)
		simulator.set_enable_all_child_collisions(index, data["springs"][index].has("colliderGroups"))
	for collider: Dictionary in data["colliders"]:
		var bone := _node_name(int(collider["node"]))
		var shape: SpringBoneCollision3D
		if collider["shape"].has("sphere"):
			var sphere := SpringBoneCollisionSphere3D.new()
			sphere.radius = collider["shape"]["sphere"]["radius"]
			sphere.position_offset = _vector(collider["shape"]["sphere"]["offset"])
			shape = sphere
		else:
			var values: Dictionary = collider["shape"]["capsule"]
			var from := _vector(values["offset"])
			var to := _vector(values["tail"])
			var capsule := SpringBoneCollisionCapsule3D.new()
			capsule.radius = values["radius"]
			capsule.height = from.distance_to(to) + 2.0 * capsule.radius
			capsule.position_offset = (from + to) * 0.5
			capsule.rotation_offset = Quaternion(Vector3.UP, from.direction_to(to))
			shape = capsule
		shape.name = "%s_%d" % [bone, simulator.get_child_count()]
		simulator.add_child(shape)
		shape.owner = root
		shape.bone_name = bone


func _bone_map(skeleton: Skeleton3D, source: Skeleton3D) -> Dictionary:
	var names := {}
	for bone: String in BONES:
		for side in ["L", "R"]:
			names[bone.replace("SIDE", side)] = String(BONES[bone]).replace("SIDE", side)
	for finger: String in FINGERS:
		for side in ["L", "R"]:
			for joint in range(1, 4):
				names["J_Bip_%s_%s%d" % [side, finger, joint]] = (
					"DEF-%s.%02d.%s" % [FINGERS[finger], joint, side]
				)
	var map := {}
	for bone: String in names:
		var target := skeleton.find_bone(bone)
		var from := source.find_bone(names[bone])
		if target < 0 or from < 0:
			push_error("Cannot map %s to %s." % [bone, names[bone]])
			return {}
		map[target] = from
	return map


## Copies each animation as model-space rotation offsets from the shared T-pose.
func _fit_animations(skeleton: Skeleton3D) -> AnimationLibrary:
	var motion := _load_model(MOTION, GLTFState.new())
	if motion == null:
		return null
	var source := motion.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var animations := motion.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	var map := _bone_map(skeleton, source)
	if map.is_empty():
		motion.free()
		return null
	var constraints := _read_constraints(skeleton)
	var hips := skeleton.find_bone("J_Bip_C_Hips")
	var scale := (
		skeleton.get_bone_global_rest(hips).origin.y / source.get_bone_global_rest(map[hips]).origin.y
	)
	print("Leg length ratio to the animation skeleton: %.3f" % scale)
	var library := AnimationLibrary.new()
	for output: String in ANIMATIONS:
		var name: String = ANIMATIONS[output]
		if not animations.has_animation(name):
			name = output
		var fitted := _fit_animation(
			animations.get_animation(name), source, skeleton, map, constraints, scale
		)
		fitted.loop_mode = Animation.LOOP_NONE if output == "Jump_Land" else Animation.LOOP_LINEAR
		library.add_animation(output, fitted)
	motion.free()
	return library


func _fit_animation(
	from: Animation, source: Skeleton3D, skeleton: Skeleton3D, map: Dictionary,
	constraints: Array[Dictionary], scale: float
) -> Animation:
	var result := Animation.new()
	result.length = from.length
	var hips := skeleton.find_bone("J_Bip_C_Hips")
	var tracks := {}
	for bone: int in map.keys() + constraints.map(func(item: Dictionary) -> int: return item["bone"]):
		tracks[bone] = result.add_track(Animation.TYPE_ROTATION_3D)
		result.track_set_path(tracks[bone], "Skeleton3D:" + skeleton.get_bone_name(bone))
	var hips_track := result.add_track(Animation.TYPE_POSITION_3D)
	result.track_set_path(hips_track, "Skeleton3D:J_Bip_C_Hips")

	var frames := maxi(1, roundi(from.length * _frame_rate()))
	for frame in range(frames + 1):
		var time := from.length * frame / frames
		var motion := _sample_pose(from, source, time)
		var pose: Array[Transform3D] = []
		for bone in range(skeleton.get_bone_count()):
			var parent := skeleton.get_bone_parent(bone)
			var above := pose[parent] if parent >= 0 else Transform3D.IDENTITY
			var transform := above * skeleton.get_bone_rest(bone)
			if map.has(bone):
				var rest := source.get_bone_global_rest(map[bone])
				var moved: Transform3D = motion[map[bone]]
				var offset := (
					moved.basis.get_rotation_quaternion() * rest.basis.get_rotation_quaternion().inverse()
				)
				var own_rest := skeleton.get_bone_global_rest(bone)
				transform.basis = Basis(offset * own_rest.basis.get_rotation_quaternion())
				if bone == hips:
					transform.origin = own_rest.origin + (moved.origin - rest.origin) * scale
					result.position_track_insert_key(hips_track, time, above.affine_inverse() * transform.origin)
			pose.append(transform)
		for item in constraints:
			_apply_constraint(item, skeleton, pose)
		for bone: int in tracks:
			var local := _local_rotation(skeleton, pose, bone)
			result.rotation_track_insert_key(tracks[bone], time, local)
	return result


func _frame_rate() -> float:
	return FRAME_RATE


func _local_rotation(skeleton: Skeleton3D, pose: Array[Transform3D], bone: int) -> Quaternion:
	var parent := skeleton.get_bone_parent(bone)
	var above := pose[parent].basis if parent >= 0 else Basis.IDENTITY
	return (above.inverse() * pose[bone].basis).get_rotation_quaternion()


func _sample_pose(from: Animation, source: Skeleton3D, time: float) -> Array[Transform3D]:
	var local: Array[Transform3D] = []
	for bone in range(source.get_bone_count()):
		local.append(source.get_bone_rest(bone))
	for track in range(from.get_track_count()):
		var bone := source.find_bone(from.track_get_path(track).get_concatenated_subnames())
		if bone < 0:
			continue
		if from.track_get_type(track) == Animation.TYPE_ROTATION_3D:
			local[bone].basis = Basis(from.rotation_track_interpolate(track, time))
		elif from.track_get_type(track) == Animation.TYPE_POSITION_3D:
			local[bone].origin = from.position_track_interpolate(track, time)
	for bone in range(source.get_bone_count()):
		var parent := source.get_bone_parent(bone)
		if parent >= 0:
			local[bone] = local[parent] * local[bone]
	return local


## VRM twist helpers keep sleeves, elbows, and thighs from collapsing.
func _read_constraints(skeleton: Skeleton3D) -> Array[Dictionary]:
	var constraints: Array[Dictionary] = []
	for node: Dictionary in _json["nodes"]:
		if not node.get("extensions", {}).has("VRMC_node_constraint"):
			continue
		var constraint: Dictionary = node["extensions"]["VRMC_node_constraint"]["constraint"]
		var kind: String = constraint.keys()[0]
		var values: Dictionary = constraint[kind]
		constraints.append({
			"bone": skeleton.find_bone(node["name"]),
			"source": skeleton.find_bone(_node_name(int(values["source"]))),
			"kind": kind,
			"axis": AXES[values["aimAxis"] if kind == "aim" else values["rollAxis"]],
			"weight": float(values.get("weight", 1.0)),
		})
	return constraints


func _apply_constraint(item: Dictionary, skeleton: Skeleton3D, pose: Array[Transform3D]) -> void:
	var bone: int = item["bone"]
	var source: int = item["source"]
	var axis: Vector3 = item["axis"]
	var above := pose[skeleton.get_bone_parent(bone)]
	var parent_rotation := above.basis.get_rotation_quaternion()
	var rest := skeleton.get_bone_rest(bone).basis.get_rotation_quaternion()
	var target: Quaternion
	if item["kind"] == "aim":
		var pointing := parent_rotation * rest * axis
		var wanted := pose[bone].origin.direction_to(pose[source].origin)
		target = parent_rotation.inverse() * Quaternion(pointing, wanted) * parent_rotation * rest
	else:
		var source_rest := skeleton.get_bone_rest(source).basis.get_rotation_quaternion()
		var turn := _local_rotation(skeleton, pose, source) * source_rest.inverse()
		turn = rest.inverse() * turn * rest
		var swing := Quaternion(axis, (turn * axis).normalized())
		target = rest * swing.inverse() * turn
	var rotation := rest.slerp(target.normalized(), item["weight"])
	pose[bone].basis = Basis(parent_rotation * rotation)
