extends SceneTree
## Characters that share the body of the player character: same skeleton and clips, own face and
## clothes. The enemies also wear a mask that shines.
##   godot --headless --path . --script res://tests/godot/shared_body_tests.gd

const NAMES: Array[String] = ["maren", "sovra", "vesk", "noct", "rook", "thorn", "cinder", "mirage", "wisp", "trooper"]
## Stands in the scene many times: no face, no hair, few surfaces, and lighter versions for the distance.
const COMMON := "trooper"
const SCENE := "res://assets/characters/%s/%s.scn"
const CLIPS := "res://assets/characters/anime_girl/clips.res"
const HEROINE := "res://assets/characters/anime_girl/anime_girl.scn"
const SHAPES: Array[String] = ["Blink", "Smile", "Angry", "Surprise"]
const EXTRA_TRIANGLES := 1.12

var _failures: int = 0


func _initialize() -> void:
	var heroine := (load(HEROINE) as PackedScene).instantiate()
	for character in NAMES:
		var before := _failures
		var mine := (load(SCENE % [character, character]) as PackedScene).instantiate()
		_test_skeleton(mine.get_node(^"Skeleton3D"), heroine.get_node(^"Skeleton3D"))
		_test_clips(mine.get_node(^"AnimationPlayer"), heroine.get_node(^"AnimationPlayer"))
		_test_meshes(mine.get_node(^"Skeleton3D"), heroine.get_node(^"Skeleton3D"))
		if character == COMMON:
			_test_common(mine)
		else:
			_test_face(mine.get_node(^"Skeleton3D/Face"))
		if character != "maren":
			_test_mask((mine.get_node(^"Skeleton3D/Body") as MeshInstance3D).mesh)
		print("%s: %d triangles, %s" % [character, _triangles(mine.get_node(^"Skeleton3D")), "ok" if _failures == before else "FAILED"])
		mine.free()
	heroine.free()
	print("Shared body tests: %s" % ("PASSED" if _failures == 0 else "%d FAILED" % _failures))
	quit(0 if _failures == 0 else 1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)


func _test_skeleton(mine: Skeleton3D, theirs: Skeleton3D) -> void:
	_check(mine.get_bone_count() == theirs.get_bone_count(), "The bone counts differ.")
	for bone in range(theirs.get_bone_count()):
		var bone_name := theirs.get_bone_name(bone)
		_check(mine.get_bone_name(bone) == bone_name, "Bone %s is missing." % bone_name)
		_check(mine.get_bone_parent(bone) == theirs.get_bone_parent(bone), "%s hangs elsewhere." % bone_name)
		if not bone_name.begins_with("Coat_"):
			_check(mine.get_bone_rest(bone).is_equal_approx(theirs.get_bone_rest(bone)), "%s rests elsewhere." % bone_name)


## Equal clips on equal bones move the feet and hold the weapons exactly as the player character does.
func _test_clips(mine: AnimationPlayer, theirs: AnimationPlayer) -> void:
	for player: AnimationPlayer in [mine, theirs]:
		_check(player.get_animation_library(&"").resource_path == CLIPS, "A character carries clips of its own.")
	_check(mine.get_animation_list() == theirs.get_animation_list(), "The clips differ.")
	var skeleton := mine.get_parent().get_node(^"Skeleton3D") as Skeleton3D
	for clip in theirs.get_animation_list():
		var a := mine.get_animation(clip)
		var b := theirs.get_animation(clip)
		_check(a.length == b.length and a.get_track_count() == b.get_track_count(), clip + " differs.")
		for track in range(b.get_track_count()):
			_check(a.track_get_path(track) == b.track_get_path(track), clip + " moves other bones.")
			_check(skeleton.find_bone(a.track_get_path(track).get_concatenated_subnames()) >= 0, clip + " moves a missing bone.")
			var keys := b.track_get_key_count(track)
			_check(a.track_get_key_count(track) == keys, clip + " has other keys.")
			_check(a.track_get_key_value(track, keys - 1) == b.track_get_key_value(track, keys - 1), clip + " ends elsewhere.")


func _test_meshes(mine: Skeleton3D, theirs: Skeleton3D) -> void:
	_check(_triangles(mine) <= _triangles(theirs) * EXTRA_TRIANGLES, "Too many triangles: %d." % _triangles(mine))
	for part: MeshInstance3D in mine.find_children("*", "MeshInstance3D", false):
		for surface in range(part.mesh.get_surface_count()):
			var arrays := part.mesh.surface_get_arrays(surface)
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			var worst := 0.0
			var highest := 0
			for vertex in range(0, weights.size(), 4):
				worst = maxf(worst, absf(weights[vertex] + weights[vertex + 1] + weights[vertex + 2] + weights[vertex + 3] - 1.0))
			for bone in bones:
				highest = maxi(highest, bone)
			_check(worst < 0.01, "%s %d: weights are off by %f." % [part.name, surface, worst])
			_check(highest < part.skin.get_bind_count(), "%s uses a bone it does not have." % part.name)
			_check(part.mesh.surface_get_material(surface) != null, "%s has a surface without material." % part.name)


func _triangles(skeleton: Skeleton3D) -> int:
	var total := 0
	for part: MeshInstance3D in skeleton.find_children("*", "MeshInstance3D", false):
		for surface in range(part.mesh.get_surface_count()):
			@warning_ignore("integer_division")
			total += part.mesh.surface_get_arrays(surface)[Mesh.ARRAY_INDEX].size() / 3
	return total


func _test_face(face: MeshInstance3D) -> void:
	for shape in SHAPES:
		_check(face.find_blend_shape_by_name(shape) >= 0, "No expression named %s." % shape)


func _test_common(mine: Node) -> void:
	_check(mine.find_children("*", "Node").size() == 3, "The common soldier has more than bones, clips, and a body.")
	var body := (mine.get_node(^"Skeleton3D/Body") as MeshInstance3D).mesh as ArrayMesh
	_check(body.get_surface_count() == 2, "The common soldier has %d surfaces." % body.get_surface_count())
	_check(_triangles(mine.get_node(^"Skeleton3D")) < 27000, "The common soldier is too heavy.")
	var data: Array = body.get(&"_surfaces")
	_check((data[0]["lods"] as Array).size() >= 6, "The common soldier has no lighter versions.")


func _test_mask(body: ArrayMesh) -> void:
	var surface := body.surface_find_by_name("Glow")
	_check(surface >= 0, "The mask does not shine.")
	if surface >= 0:
		_check((body.surface_get_material(surface) as StandardMaterial3D).emission_enabled, "The mask has no light.")
