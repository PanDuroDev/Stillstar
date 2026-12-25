extends "res://tools/build_character_assets.gd"
## Fits the animations made by tools/character_motion/build_motion.py to the character.
##
## godot --headless --path . --script res://tools/fit_character_motion.gd -- output.scn
##
## The output is the character with the new animations and a "Weapon" bone in its right hand.
## Attacks and other clips that travel keep their path as "travel" metadata, one point per
## 1/60 s, instead of moving the hips, so the game can move the body with it.

const HAND_MADE := "res://.asset_cache/character/motion.glb"
const DETAILS := "res://.asset_cache/character/motion.json"
const CHARACTER := OUTPUT + "/anime_girl.scn"
const WEAPON := "Weapon"
## Hip sway shorter than this many frames stays in the clip.
const SWAY_FRAMES := 8
const TRAVEL_THRESHOLD := 0.25


func _initialize() -> void:
	var arguments := OS.get_cmdline_user_args()
	if arguments.size() != 1:
		push_error("Give the output scene's path.")
		quit(1)
		return
	# Loading the original model fills in the twist constraints.
	var state := GLTFState.new()
	var original := _load_model(MODEL, state)
	var motion := _load_motion()
	if original == null or motion == null:
		quit(1)
		return
	if _json.is_empty():
		_json = state.json
	original.free()

	var character := (load(CHARACTER) as PackedScene).instantiate() as Node3D
	var skeleton := character.get_node("Skeleton3D") as Skeleton3D
	var source := motion.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var player := motion.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	if skeleton.find_bone(WEAPON) < 0:
		_add_weapon_bone(skeleton, source)

	var map := {}
	for bone in range(source.get_bone_count()):
		var target := skeleton.find_bone(source.get_bone_name(bone))
		if target >= 0:
			map[target] = bone
	var constraints := _read_constraints(skeleton)
	var details: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DETAILS))
	var library := AnimationLibrary.new()
	for name: String in details:
		var fitted := _fit_animation(player.get_animation(name), source, skeleton, map, constraints, 1.0)
		if not details[name]["loop"]:
			_extract_travel(fitted)
		if details[name].has("road"):
			fitted.set_meta(&"road", details[name]["road"])
		fitted.optimize(0.002, 0.002, 4)
		fitted.loop_mode = Animation.LOOP_LINEAR if details[name]["loop"] else Animation.LOOP_NONE
		library.add_animation(name, fitted)
	motion.free()

	var animations := character.get_node("AnimationPlayer") as AnimationPlayer
	animations.remove_animation_library(&"")
	animations.add_animation_library(&"", library)
	var packed := PackedScene.new()
	var error := packed.pack(character)
	if error == OK:
		error = ResourceSaver.save(packed, arguments[0], ResourceSaver.FLAG_COMPRESS)
	character.free()
	print("Fitted %d animations: %s" % [library.get_animation_list().size(), error_string(error)])
	quit(0 if error == OK else 1)


func _load_motion() -> Node:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_file(HAND_MADE, state) != OK:
		push_error("Run tools/character_motion/build_motion.py in Blender first.")
		return null
	return document.generate_scene(state, _frame_rate())


func _add_weapon_bone(skeleton: Skeleton3D, source: Skeleton3D) -> void:
	var hand := skeleton.find_bone("J_Bip_R_Hand")
	var place := source.get_bone_global_rest(source.find_bone(WEAPON)).origin
	var bone := skeleton.add_bone(WEAPON)
	skeleton.set_bone_parent(bone, hand)
	var above := skeleton.get_bone_global_rest(hand)
	skeleton.set_bone_rest(bone, above.affine_inverse() * Transform3D(Basis.IDENTITY, place))
	skeleton.reset_bone_pose(bone)


## Moves the hips' smoothed path over the ground from the hip track to metadata.
func _extract_travel(animation: Animation) -> void:
	var track := animation.find_track(^"Skeleton3D:J_Bip_C_Hips", Animation.TYPE_POSITION_3D)
	var count := animation.track_get_key_count(track)
	var path := PackedVector3Array()
	for key in range(count):
		path.append(animation.track_get_key_value(track, key))
	if Vector2(path[-1].x - path[0].x, path[-1].z - path[0].z).length() < TRAVEL_THRESHOLD:
		return
	var travel := PackedVector2Array()
	for key in range(count):
		# The window shrinks at the ends, so the clip starts and stops exactly on its path.
		var reach := mini(SWAY_FRAMES, mini(key, count - 1 - key))
		var sum := Vector3.ZERO
		for near in range(key - reach, key + reach + 1):
			sum += path[near]
		var middle := sum / (2 * reach + 1) - path[0]
		travel.append(Vector2(middle.x, middle.z))
	for key in range(count):
		animation.track_set_key_value(
			track, key, path[key] - Vector3(travel[key].x, 0.0, travel[key].y)
		)
	animation.set_meta("travel", travel)


## Fast strikes need every frame that Blender baked.
func _frame_rate() -> float:
	return 60.0
