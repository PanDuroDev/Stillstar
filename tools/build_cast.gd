extends "res://tools/build_character_assets.gd"
## Builds the scenes of the original characters made by tools/characters/build.py.
##   blender --background --factory-startup --python tools/characters/build.py -- maren
##   godot --headless --path . --script res://tools/build_cast.gd -- --textures maren
##   godot --headless --path . --import
##   godot --headless --path . --script res://tools/build_cast.gd -- maren
## --draft puts the unpacked textures into a scene in .asset_cache/cast instead.
##
## The movement comes from .asset_cache/character/motion.glb; see tools/character_motion.

const SOURCE := "res://.asset_cache/cast/"
const TARGET := "res://assets/characters/"
const CAST_TOON := "res://resources/shaders/cast_toon.gdshader"
const CAST_OUTLINE := "res://resources/shaders/cast_outline.gdshader"
const HAND_MADE := "res://.asset_cache/character/motion.glb"
const DETAILS := "res://.asset_cache/character/motion.json"
const SHEETS := {"Skin": "Face", "Eyes": "Face", "Hair": "Hair", "Outfit": "Outfit"}
const TWISTS: Array[Array] = [
	["J_Aim_%s_UpperLeg", "aim", Vector3.DOWN, "J_Bip_%s_LowerLeg", 1.0],
	["J_Aim_%s_Shoulder", "aim", Vector3.RIGHT, "J_Bip_%s_LowerArm", 1.0],
	["J_Roll_%s_UpperArm", "roll", Vector3.RIGHT, "J_Bip_%s_UpperArm", 0.5],
	["J_Roll_%s_Hand", "roll", Vector3.RIGHT, "J_Bip_%s_Hand", 1.0],
	["J_Roll_%s_LowerArm", "roll", Vector3.RIGHT, "J_Bip_%s_Hand", 0.5],
	["J_Roll_%s_Elbow", "roll", Vector3.UP, "J_Bip_%s_LowerArm", 0.5],
]
## From the wrist to the middle of a held grip, for the right hand; the left one mirrors x.
const PALM := Vector3(-0.056, -0.027, 0.0)
const SWAY_FRAMES := 8
const TRAVEL_THRESHOLD := 0.25

var _is_draft := false
var _details: Dictionary
var _motion: Node
var _hand_scale := 1.0


func _initialize() -> void:
	var names: Array[String] = []
	var is_texture_step := false
	for argument in OS.get_cmdline_user_args():
		match argument:
			"--draft":
				_is_draft = true
			"--textures":
				is_texture_step = true
			_:
				names.append(argument)
	var error := OK
	if not is_texture_step:
		_details = JSON.parse_string(FileAccess.get_file_as_string(DETAILS))
		var document := GLTFDocument.new()
		var state := GLTFState.new()
		error = document.append_from_file(HAND_MADE, state)
		if error == OK:
			_motion = document.generate_scene(state, 60.0)
	for name in names:
		if error == OK:
			error = _copy_textures(name) if is_texture_step else _build_one(name)
		print(name, ": ", error_string(error))
	if _motion != null:
		_motion.free()
	quit(0 if error == OK else 1)


func _copy_textures(name: String) -> Error:
	var folder := TARGET + name + "/textures/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	for sheet: String in ["Face", "Hair", "Outfit"]:
		var bytes := FileAccess.get_file_as_bytes(SOURCE + name + "_" + sheet + ".png")
		if bytes.is_empty():
			return ERR_FILE_CANT_READ
		var file := FileAccess.open(folder + sheet + ".png", FileAccess.WRITE)
		file.store_buffer(bytes)
		file.close()
		if not FileAccess.file_exists(folder + sheet + ".png.import"):
			var settings := ConfigFile.new()
			settings.set_value("remap", "importer", "texture")
			settings.set_value("params", "compress/mode", 2)
			settings.set_value("params", "compress/high_quality", true)
			settings.set_value("params", "mipmaps/generate", true)
			settings.save(folder + sheet + ".png.import")
	return OK


func _texture(name: String, sheet: String) -> Texture2D:
	if not _is_draft:
		return load(TARGET + name + "/textures/" + sheet + ".png")
	var image := Image.load_from_file(ProjectSettings.globalize_path(SOURCE + name + "_" + sheet + ".png"))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


func _build_one(name: String) -> Error:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(SOURCE + name + ".json"))
	if not data is Dictionary:
		push_error("Run tools/characters/build.py in Blender first.")
		return ERR_FILE_CANT_READ
	var bytes := FileAccess.get_file_as_bytes(SOURCE + name + ".bin")
	_hand_scale = data["hand_scale"]
	var root := Node3D.new()
	root.name = String(data["title"])
	var skeleton := Skeleton3D.new()
	skeleton.name = "Skeleton3D"
	root.add_child(skeleton)
	skeleton.owner = root
	var skin := Skin.new()
	for bone: Array in data["bones"]:
		var index := skeleton.add_bone(bone[0])
		var parent := skeleton.find_bone(bone[1]) if bone[1] != "" else -1
		var turn := Quaternion(bone[3][0], bone[3][1], bone[3][2], bone[3][3]).normalized()
		var place := Transform3D(Basis(turn), Vector3(bone[2][0], bone[2][1], bone[2][2]))
		if parent >= 0:
			skeleton.set_bone_parent(index, parent)
			place = skeleton.get_bone_global_rest(parent).affine_inverse() * place
		skeleton.set_bone_rest(index, place)
	skeleton.reset_bone_poses()
	for bone in range(skeleton.get_bone_count()):
		skin.add_named_bind(skeleton.get_bone_name(bone), skeleton.get_bone_global_rest(bone).affine_inverse())
	var materials := _cast_materials(name, data["materials"])
	for mesh_name: String in data["meshes"]:
		var instance := MeshInstance3D.new()
		instance.name = mesh_name
		instance.mesh = _cast_mesh(data["meshes"][mesh_name], bytes, materials)
		instance.skin = skin
		skeleton.add_child(instance)
		instance.owner = root
		instance.skeleton = ^".."
		if mesh_name == "Face":
			# The hair casts the head's shadow; the face must not draw one on itself.
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cast_springs(skeleton, data, root)
	if data.has("coat"):
		_cast_coat(skeleton, data["coat"], root)
	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	root.add_child(player)
	player.owner = root
	var library := _cast_motion(skeleton, data["leg_scale"])
	if data.has("stance"):
		library.add_animation(&"Stance", _stance(skeleton, data["stance"]))
	player.add_animation_library(&"", library)
	var life := (load("res://scripts/characters/face_life.gd") as GDScript).new() as Node
	life.name = "FaceLife"
	root.add_child(life)
	life.owner = root
	root.set_meta("license", "Made for this project; movement after Quaternius, CC0")
	var packed := PackedScene.new()
	var error := packed.pack(root)
	if error == OK:
		var path := SOURCE + name + ".scn" if _is_draft else TARGET + name + "/" + name + ".scn"
		error = ResourceSaver.save(packed, path, ResourceSaver.FLAG_COMPRESS)
	root.free()
	return error


func _cast_materials(name: String, looks: Dictionary) -> Dictionary:
	var materials := {}
	for surface: String in looks:
		var material := ShaderMaterial.new()
		material.shader = load(CAST_TOON)
		var texture := _texture(name, SHEETS[surface])
		material.set_shader_parameter("albedo_texture", texture)
		var outline := ShaderMaterial.new()
		outline.shader = load(CAST_OUTLINE)
		outline.set_shader_parameter("albedo_texture", texture)
		for key: String in looks[surface]:
			var value: Variant = looks[surface][key]
			if value is String:
				value = Color(value as String)
			(outline if key == "line_tint" else material).set_shader_parameter(key, value)
		material.next_pass = outline
		material.resource_name = surface
		materials[surface] = material
	return materials


func _floats(bytes: PackedByteArray, at: Array) -> PackedFloat32Array:
	return bytes.slice(int(at[0]), int(at[0]) + int(at[1])).to_float32_array()


func _ints(bytes: PackedByteArray, at: Array) -> PackedInt32Array:
	return bytes.slice(int(at[0]), int(at[0]) + int(at[1])).to_int32_array()


func _vectors(values: PackedFloat32Array) -> PackedVector3Array:
	var result := PackedVector3Array()
	@warning_ignore("integer_division")
	result.resize(values.size() / 3)
	for index in range(result.size()):
		result[index] = Vector3(values[index * 3], values[index * 3 + 1], values[index * 3 + 2])
	return result


func _cast_mesh(data: Dictionary, bytes: PackedByteArray, materials: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	# Whole shapes, not differences: a difference of zero cannot be packed as a normal.
	mesh.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_NORMALIZED
	for shape: String in data["shapes"]:
		mesh.add_blend_shape(shape)
	for surface: String in data["surfaces"]:
		var entry: Dictionary = data["surfaces"][surface]
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _vectors(_floats(bytes, entry["points"]))
		arrays[Mesh.ARRAY_NORMAL] = _vectors(_floats(bytes, entry["normals"]))
		arrays[Mesh.ARRAY_TANGENT] = _floats(bytes, entry["hulls"])
		var uvs := _floats(bytes, entry["uvs"])
		var pairs := PackedVector2Array()
		for index in range(0, uvs.size(), 2):
			pairs.append(Vector2(uvs[index], uvs[index + 1]))
		arrays[Mesh.ARRAY_TEX_UV] = pairs
		var tones := _floats(bytes, entry["colors"])
		var colors := PackedColorArray()
		for index in range(0, tones.size(), 4):
			colors.append(Color(tones[index], tones[index + 1], tones[index + 2]))
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_BONES] = _ints(bytes, entry["bones"])
		arrays[Mesh.ARRAY_WEIGHTS] = _floats(bytes, entry["weights"])
		arrays[Mesh.ARRAY_INDEX] = _ints(bytes, entry["indices"])
		var shapes: Array[Array] = []
		for shape: String in data["shapes"]:
			var change := []
			change.resize(Mesh.ARRAY_MAX)
			var there := _vectors(_floats(bytes, entry["shapes"][shape]))
			for index in range(there.size()):
				there[index] += arrays[Mesh.ARRAY_VERTEX][index]
			change[Mesh.ARRAY_VERTEX] = there
			change[Mesh.ARRAY_NORMAL] = arrays[Mesh.ARRAY_NORMAL]
			change[Mesh.ARRAY_TANGENT] = arrays[Mesh.ARRAY_TANGENT]
			shapes.append(change)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, shapes)
		var last := mesh.get_surface_count() - 1
		mesh.surface_set_name(last, surface)
		mesh.surface_set_material(last, materials[surface])
	return mesh


## data.springs: [first bone, last bone, stiffness, drag, gravity, radius];
## data.guards: [bone, from, to, radius] in the space of the bone.
func _cast_springs(skeleton: Skeleton3D, data: Dictionary, root: Node) -> void:
	var simulator := SpringBoneSimulator3D.new()
	simulator.name = "SpringBones"
	skeleton.add_child(simulator)
	simulator.owner = root
	var springs: Array = data["springs"]
	simulator.setting_count = springs.size()
	for index in range(springs.size()):
		var spring: Array = springs[index]
		simulator.set_root_bone_name(index, spring[0])
		simulator.set_end_bone_name(index, spring[1])
		simulator.set_stiffness(index, spring[2])
		simulator.set_drag(index, spring[3])
		simulator.set_gravity(index, spring[4])
		simulator.set_radius(index, spring[5])
		simulator.set_enable_all_child_collisions(index, true)
	for guard: Array in data["guards"]:
		var capsule := SpringBoneCollisionCapsule3D.new()
		var bone := skeleton.find_bone(guard[0])
		var back := skeleton.get_bone_global_rest(bone).affine_inverse()
		var from := back * _vector(guard[1])
		var to := back * _vector(guard[2])
		capsule.radius = guard[3]
		capsule.height = from.distance_to(to) + 2.0 * capsule.radius
		capsule.position_offset = (from + to) * 0.5
		if from.distance_to(to) > 0.001:
			capsule.rotation_offset = Quaternion(Vector3.UP, from.direction_to(to))
		capsule.name = "%s_%d" % [guard[0], simulator.get_child_count()]
		simulator.add_child(capsule)
		capsule.owner = root
		capsule.bone_name = guard[0]


func _cast_coat(skeleton: Skeleton3D, coat: Dictionary, root: Node) -> void:
	var cloth := CoatCloth.new()
	cloth.name = "CoatCloth"
	skeleton.add_child(cloth)
	cloth.owner = root
	var hips := skeleton.get_bone_global_rest(skeleton.find_bone(CoatCloth.HIPS)).affine_inverse()
	cloth.columns = int(coat["columns"])
	var points := PackedVector3Array()
	for point: Array in coat["points"]:
		points.append(hips * _vector(point))
	cloth.rest_points = points
	var guard_bones := PackedStringArray()
	var guards := PackedVector4Array()
	for guard: Array in coat["guards"]:
		var bone := skeleton.get_bone_global_rest(skeleton.find_bone(guard[0])).affine_inverse()
		var at := bone * Vector3(guard[1], guard[2], guard[3])
		guard_bones.append(guard[0])
		guards.append(Vector4(at.x, at.y, at.z, guard[4]))
	cloth.guard_bones = guard_bones
	cloth.guards = guards


func _twist_list(skeleton: Skeleton3D) -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for twist in TWISTS:
		for side: String in ["L", "R"]:
			var axis: Vector3 = twist[2]
			if twist[1] == "aim" and side == "R" and axis == Vector3.RIGHT:
				axis = Vector3.LEFT
			list.append({
				"bone": skeleton.find_bone(twist[0] % side), "source": skeleton.find_bone(twist[3] % side),
				"kind": twist[1], "axis": axis, "weight": twist[4],
			})
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["bone"] < b["bone"])
	return list


func _cast_motion(skeleton: Skeleton3D, leg_scale: float) -> AnimationLibrary:
	var source := _motion.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var player := _motion.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	var map := {}
	for bone in range(source.get_bone_count()):
		var target := skeleton.find_bone(source.get_bone_name(bone))
		if target >= 0:
			map[target] = bone
	var twists := _twist_list(skeleton)
	var library := AnimationLibrary.new()
	for name: String in _details:
		var detail: Dictionary = _details[name]
		# Longer legs take longer steps, in a time that is longer by the same share, so that a
		# planted foot stays on the ground at the speeds the game knows.
		var pace := leg_scale if float(detail["speed"]) > 0.0 else 1.0
		var fitted := _cast_animation(
			player.get_animation(name), source, skeleton, map, twists, leg_scale, pace, detail["weapon"] != ""
		)
		if not detail["loop"]:
			_extract_travel(fitted)
		fitted.optimize(0.002, 0.002, 4)
		fitted.loop_mode = Animation.LOOP_LINEAR if detail["loop"] else Animation.LOOP_NONE
		library.add_animation(name, fitted)
	return library


func _cast_animation(
	from: Animation, source: Skeleton3D, skeleton: Skeleton3D, map: Dictionary,
	twists: Array[Dictionary], scale: float, pace: float, holds_weapon: bool
) -> Animation:
	var result := Animation.new()
	result.length = from.length * pace
	var hips := skeleton.find_bone("J_Bip_C_Hips")
	var tracks := {}
	for bone: int in map.keys() + twists.map(func(item: Dictionary) -> int: return item["bone"]):
		tracks[bone] = result.add_track(Animation.TYPE_ROTATION_3D)
		result.track_set_path(tracks[bone], "Skeleton3D:" + skeleton.get_bone_name(bone))
	var hips_track := result.add_track(Animation.TYPE_POSITION_3D)
	result.track_set_path(hips_track, "Skeleton3D:J_Bip_C_Hips")
	var frames := maxi(1, roundi(from.length * 60.0))
	for frame in range(frames + 1):
		var motion := _sample_pose(from, source, from.length * frame / frames)
		var time := result.length * frame / frames
		var pose: Array[Transform3D] = []
		for bone in range(skeleton.get_bone_count()):
			var parent := skeleton.get_bone_parent(bone)
			var transform := (pose[parent] if parent >= 0 else Transform3D.IDENTITY) * skeleton.get_bone_rest(bone)
			if map.has(bone):
				transform.basis = Basis(_turned(motion, source, map[bone]) * _rest_turn(skeleton, bone))
				if bone == hips:
					var moved := motion[map[bone]].origin - source.get_bone_global_rest(map[bone]).origin
					transform.origin = skeleton.get_bone_global_rest(bone).origin + moved * scale
					result.position_track_insert_key(hips_track, time, transform.origin)
			pose.append(transform)
		if holds_weapon:
			_reach_second_grip(skeleton, source, motion, pose)
		for item in twists:
			_apply_constraint(item, skeleton, pose)
		for bone: int in tracks:
			result.rotation_track_insert_key(tracks[bone], time, _local_rotation(skeleton, pose, bone))
	return result


## The character's own way to stand, from turns in degrees around her axes in the T-pose. The feet
## are planted, and she breathes.
func _stance(skeleton: Skeleton3D, stance: Dictionary) -> Animation:
	var result := Animation.new()
	result.length = 4.0
	result.loop_mode = Animation.LOOP_LINEAR
	var twists := _twist_list(skeleton)
	var hips := skeleton.find_bone("J_Bip_C_Hips")
	var tracks := {}
	for bone in range(skeleton.get_bone_count()):
		var name := skeleton.get_bone_name(bone)
		if name.begins_with("J_Bip") or name.begins_with("J_Aim") or name.begins_with("J_Roll") or name == "Weapon":
			tracks[bone] = result.add_track(Animation.TYPE_ROTATION_3D)
			result.track_set_path(tracks[bone], "Skeleton3D:" + name)
	var hips_track := result.add_track(Animation.TYPE_POSITION_3D)
	result.track_set_path(hips_track, "Skeleton3D:J_Bip_C_Hips")
	var turns: Dictionary = stance["turns"]
	for step in range(25):
		var time := result.length * step / 24.0
		var breath := sin(TAU * time / result.length)
		var pose: Array[Transform3D] = []
		for bone in range(skeleton.get_bone_count()):
			var name := skeleton.get_bone_name(bone)
			var parent := skeleton.get_bone_parent(bone)
			var transform := (pose[parent] if parent >= 0 else Transform3D.IDENTITY) * skeleton.get_bone_rest(bone)
			var turn := Vector3.ZERO
			if turns.has(name):
				turn = _vector(turns[name])
			if name == "J_Bip_C_Chest":
				turn.x -= breath * 1.1
			elif name == "J_Bip_C_Neck":
				turn.x += breath * 0.8
			elif name.ends_with("UpperArm"):
				turn.z += breath * (0.8 if name.contains("_L_") else -0.8)
			var rest := _rest_turn(skeleton, bone)
			var above := _rest_turn(skeleton, parent) if parent >= 0 else Quaternion.IDENTITY
			var moved := Quaternion.from_euler(turn * PI / 180.0)
			var parent_turn := (pose[parent].basis.get_rotation_quaternion() * above.inverse()) if parent >= 0 else Quaternion.IDENTITY
			transform.basis = Basis(parent_turn * moved * rest)
			if bone == hips:
				transform.origin += _vector(stance["hips"]) + Vector3(0.0, breath * 0.0012, 0.0)
				result.position_track_insert_key(hips_track, time, transform.origin)
			pose.append(transform)
		for side: String in ["L", "R"]:
			_plant(skeleton, pose, side, stance["feet"][side])
		for item in twists:
			_apply_constraint(item, skeleton, pose)
		for bone: int in tracks:
			result.rotation_track_insert_key(tracks[bone], time, _local_rotation(skeleton, pose, bone))
	return result


## Bends one leg so that its foot stands flat at foot = [x, z, yaw in degrees, heel lift].
func _plant(skeleton: Skeleton3D, pose: Array[Transform3D], side: String, foot: Array) -> void:
	var upper := skeleton.find_bone("J_Bip_%s_UpperLeg" % side)
	var lower := skeleton.find_bone("J_Bip_%s_LowerLeg" % side)
	var ankle := skeleton.find_bone("J_Bip_%s_Foot" % side)
	var yaw := Quaternion(Vector3.UP, deg_to_rad(foot[2]))
	var rest_upper := skeleton.get_bone_global_rest(upper).origin
	var rest_lower := skeleton.get_bone_global_rest(lower).origin
	var rest_ankle := skeleton.get_bone_global_rest(ankle).origin
	var goal := Vector3(foot[0], rest_ankle.y + float(foot[3]), foot[1])
	var from := pose[upper].origin
	var a := rest_upper.distance_to(rest_lower)
	var b := rest_lower.distance_to(rest_ankle)
	var distance := clampf(from.distance_to(goal), 0.1, a + b - 0.001)
	var axis := (goal - from).normalized()
	var along := (a * a - b * b + distance * distance) / (2.0 * distance)
	var bend := (yaw * Vector3.BACK).slide(axis).normalized()
	var knee := from + axis * along + bend * sqrt(maxf(a * a - along * along, 0.0))
	var end := from + axis * distance
	var turn_a := Quaternion((yaw * (rest_lower - rest_upper)).normalized(), (knee - from).normalized()) * yaw
	var turn_b := Quaternion((yaw * (rest_ankle - rest_lower)).normalized(), (end - knee).normalized()) * yaw
	pose[upper].basis = Basis(turn_a * _rest_turn(skeleton, upper))
	pose[lower] = Transform3D(Basis(turn_b * _rest_turn(skeleton, lower)), knee)
	var pitch := Quaternion(yaw * Vector3.RIGHT, asin(clampf(float(foot[3]) / 0.13, 0.0, 0.9)))
	pose[ankle] = Transform3D(Basis(pitch * yaw * _rest_turn(skeleton, ankle)), end)
	for bone in range(ankle + 1, skeleton.get_bone_count()):
		var parent := skeleton.get_bone_parent(bone)
		if parent == ankle:
			pose[bone] = pose[parent] * skeleton.get_bone_rest(bone)
			pose[bone].basis = Basis(yaw * _rest_turn(skeleton, bone))


func _rest_turn(skeleton: Skeleton3D, bone: int) -> Quaternion:
	return skeleton.get_bone_global_rest(bone).basis.get_rotation_quaternion()


func _turned(motion: Array[Transform3D], source: Skeleton3D, bone: int) -> Quaternion:
	return motion[bone].basis.get_rotation_quaternion() * _rest_turn(source, bone).inverse()


## Where the source's left hand works at the weapon, the character's left hand goes to the same
## place on it, whatever the width of the shoulders and the length of the arms.
func _reach_second_grip(
	skeleton: Skeleton3D, source: Skeleton3D, motion: Array[Transform3D], pose: Array[Transform3D]
) -> void:
	var their_right := source.find_bone("J_Bip_R_Hand")
	var their_left := source.find_bone("J_Bip_L_Hand")
	var weapon := _turned(motion, source, source.find_bone("Weapon"))
	var turn_left := _turned(motion, source, their_left)
	var mirrored := Vector3(-PALM.x, PALM.y, PALM.z)
	var held := motion[their_right].origin + _turned(motion, source, their_right) * PALM
	var second := motion[their_left].origin + turn_left * mirrored
	var share := smoothstep(0.46, 0.30, held.distance_to(second))
	if share <= 0.0:
		return
	var hand := skeleton.find_bone("J_Bip_L_Hand")
	var upper := skeleton.find_bone("J_Bip_L_UpperArm")
	var lower := skeleton.find_bone("J_Bip_L_LowerArm")
	var own_weapon := pose[skeleton.find_bone("Weapon")]
	# The weapon keeps its direction, so the way between the grips is the same.
	var goal := own_weapon.origin + (second - held) - turn_left * (mirrored * _hand_scale)
	goal = pose[hand].origin.lerp(goal, share)
	var shoulder := pose[upper].origin
	var length_a := skeleton.get_bone_global_rest(upper).origin.distance_to(skeleton.get_bone_global_rest(lower).origin)
	var length_b := skeleton.get_bone_global_rest(lower).origin.distance_to(skeleton.get_bone_global_rest(hand).origin)
	var way := goal - shoulder
	var distance := clampf(way.length(), absf(length_a - length_b) + 0.01, length_a + length_b - 0.0015)
	var axis := way.normalized()
	var elbow := pose[lower].origin
	var bend := (elbow - shoulder).slide(axis)
	bend = bend.normalized() if bend.length() > 0.001 else Vector3.DOWN.slide(axis).normalized()
	var along := (length_a * length_a - length_b * length_b + distance * distance) / (2.0 * distance)
	var knee := shoulder + axis * along + bend * sqrt(maxf(length_a * length_a - along * along, 0.0))
	var end := shoulder + axis * distance
	var first := Quaternion((elbow - shoulder).normalized(), (knee - shoulder).normalized())
	var before := (pose[hand].origin - elbow).normalized()
	var next := Quaternion(before, (end - knee).normalized())
	var shift := {upper: first, lower: next}
	var hand_basis := pose[hand].basis
	for bone in range(upper, skeleton.get_bone_count()):
		var parent := skeleton.get_bone_parent(bone)
		if parent < 0 or not (bone == upper or shift.has(parent) or shift.has(-parent)):
			continue
		if bone != upper:
			pose[bone].origin = (pose[parent] * skeleton.get_bone_rest(bone)).origin
		if shift.has(bone):
			pose[bone].basis = Basis(shift[bone] as Quaternion) * pose[bone].basis
		elif bone == hand:
			pose[bone].basis = hand_basis
			shift[-bone] = true
		else:
			if not shift.has(-parent):
				pose[bone].basis = pose[parent].basis * skeleton.get_bone_rest(bone).basis
			shift[-bone] = true


## Moves the hips' smoothed path over the ground from the hip track to metadata, one point per
## 1/60 s, as tools/fit_character_motion.gd does.
func _extract_travel(animation: Animation) -> void:
	var track := animation.find_track(^"Skeleton3D:J_Bip_C_Hips", Animation.TYPE_POSITION_3D)
	var path := PackedVector3Array()
	for key in range(animation.track_get_key_count(track)):
		path.append(animation.track_get_key_value(track, key))
	var count := path.size()
	if Vector2(path[-1].x - path[0].x, path[-1].z - path[0].z).length() < TRAVEL_THRESHOLD:
		return
	var travel := PackedVector2Array()
	for key in range(count):
		var reach := mini(SWAY_FRAMES, mini(key, count - 1 - key))
		var sum := Vector3.ZERO
		for near in range(key - reach, key + reach + 1):
			sum += path[near]
		var middle := sum / (2 * reach + 1) - path[0]
		travel.append(Vector2(middle.x, middle.z))
	for key in range(count):
		animation.track_set_key_value(track, key, path[key] - Vector3(travel[key].x, 0.0, travel[key].y))
	animation.set_meta("travel", travel)
