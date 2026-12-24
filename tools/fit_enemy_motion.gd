extends "res://tools/fit_character_motion.gd"
## Fits the clips made by tools/character_motion/enemy_clips.py or talk_clips.py to the shared
## body and stores them as an animation library of their own. The character scene is only read.
##
## godot --headless --path . --script res://tools/fit_enemy_motion.gd [-- talk]

const FOLDER := "res://.asset_cache/character/%s/motion."
const LIBRARIES := {"enemy": "res://assets/animations/enemy_arms.res", "talk": "res://assets/animations/talk.res"}


func _initialize() -> void:
	var kind := "talk" if "talk" in OS.get_cmdline_user_args() else "enemy"
	var destination: String = LIBRARIES[kind]
	# Loading the original model fills in the twist constraints.
	var state := GLTFState.new()
	var original := _load_model(MODEL, state)
	var document := GLTFDocument.new()
	var motion_state := GLTFState.new()
	if original == null or document.append_from_file(FOLDER % kind + "glb", motion_state) != OK:
		push_error("Run tools/character_motion/%s_clips.py in Blender first." % kind)
		quit(1)
		return
	if _json.is_empty():
		_json = state.json
	original.free()
	var motion := document.generate_scene(motion_state, _frame_rate())
	var character := (load(CHARACTER) as PackedScene).instantiate() as Node3D
	var skeleton := character.get_node("Skeleton3D") as Skeleton3D
	var source := motion.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var player := motion.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	var map := {}
	for bone in range(source.get_bone_count()):
		var target := skeleton.find_bone(source.get_bone_name(bone))
		if target >= 0:
			map[target] = bone
	var constraints := _read_constraints(skeleton)
	var details: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FOLDER % kind + "json"))
	var library := AnimationLibrary.new()
	for clip: String in details:
		var fitted := _fit_animation(player.get_animation(clip), source, skeleton, map, constraints, 1.0)
		if not details[clip]["loop"]:
			_extract_travel(fitted)
		fitted.optimize(0.002, 0.002, 4)
		fitted.loop_mode = Animation.LOOP_LINEAR if details[clip]["loop"] else Animation.LOOP_NONE
		library.add_animation(clip, fitted)
	motion.free()
	character.free()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(destination.get_base_dir()))
	var error := ResourceSaver.save(library, destination, ResourceSaver.FLAG_COMPRESS)
	print("Fitted %d %s animations: %s" % [library.get_animation_list().size(), kind, error_string(error)])
	quit(0 if error == OK else 1)
