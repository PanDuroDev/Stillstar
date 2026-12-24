class_name TitlePage
extends ListPage
## The first screen: the logo of the game on ink, beside the living world.


func _init() -> void:
	super(["STILL", "STAR"], 148, [
		["START", &"start"], ["SETTINGS", &"settings"], ["CONTROLS", &"controls"], ["QUIT", &"quit"],
	])


func _make_word(headline: PackedStringArray, letters: int) -> CutWord:
	return TitleLogo.new(headline, letters)


func hints() -> Array[Array]:
	return [[[&"ui_up", &"ui_down"], "Choose"], [[&"ui_accept"], "Select"]]
