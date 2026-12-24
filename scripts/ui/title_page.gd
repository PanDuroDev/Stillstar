class_name TitlePage
extends ListPage
## The first screen: the name of the game on ink, beside the living world.


func _init() -> void:
	super(["OPEN", "WORLD"], 148, [
		["START", &"start"], ["SETTINGS", &"settings"], ["CONTROLS", &"controls"], ["QUIT", &"quit"],
	])


func _head_room() -> float:
	return 60.0


func hints() -> Array[Array]:
	return [[[&"ui_up", &"ui_down"], "Choose"], [[&"ui_accept"], "Select"]]


func _draw() -> void:
	super()
	UiStyle.write(self, _word.position + Vector2(4.0, -22.0), "STYLIZED", 44, Color(UiStyle.PAPER, arrival))
