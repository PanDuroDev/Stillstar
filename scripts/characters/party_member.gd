class_name PartyMember
extends Resource
## One character that the player can switch to. The scene must have the same skeleton and
## clips as the player's own character, because only what covers the bones is exchanged.

@export var id: StringName
## A path instead of a scene: a character that this copy of the game lacks is left out.
@export_file("*.scn", "*.tscn") var scene_path: String
## The ids of the weapons that are hers. Without any, she may use them all.
@export var weapon_ids: Array[StringName] = []


func is_present() -> bool:
	return not id.is_empty() and ResourceLoader.exists(scene_path)
