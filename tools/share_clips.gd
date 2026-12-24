extends SceneTree
## Moves the clips of the player character into a file of their own. Every character on the same
## skeleton points to that file, so the clips are stored and loaded once.
##   godot --headless --path . --script res://tools/share_clips.gd
## Run it after fit_character_motion.gd. Characters made from the player character by
## build_restyle.gd and build_trooper.gd then keep the pointer; build them again when clips change.

const CHARACTER := "res://assets/characters/anime_girl/anime_girl.scn"
const CLIPS := "res://assets/characters/anime_girl/clips.res"


func _initialize() -> void:
	var character := (load(CHARACTER) as PackedScene).instantiate()
	var player := character.get_node(^"AnimationPlayer") as AnimationPlayer
	var library := player.get_animation_library(&"")
	if library.resource_path == CLIPS:
		print("The clips are shared already.")
		character.free()
		quit()
		return
	library.take_over_path(CLIPS)
	var error := ResourceSaver.save(library, CLIPS, ResourceSaver.FLAG_COMPRESS)
	var packed := PackedScene.new()
	if error == OK:
		error = packed.pack(character)
	if error == OK:
		error = ResourceSaver.save(packed, CHARACTER, ResourceSaver.FLAG_COMPRESS)
	print("Shared %d clips: %s" % [library.get_animation_list().size(), error_string(error)])
	character.free()
	quit(0 if error == OK else 1)
