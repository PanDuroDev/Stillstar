class_name PausePage
extends ListPage
## The game stands still behind the list, and the name of the place stands above the headline.

## Where the player is.
var area: String = ""


func _init() -> void:
	super(["PAUSED"], 128, [
		["RESUME", &"resume"], ["MAP", &"map"], ["TASKS", &"tasks"], ["CONTROLS", &"controls"], ["SETTINGS", &"settings"], ["QUIT", &"quit"],
	])
	share = 0.4


func hints() -> Array[Array]:
	return [[[&"ui_accept"], "Select"], [[&"pause_game"], "Resume"]]


func _head_room() -> float:
	return 64.0


func _draw() -> void:
	super()
	UiStyle.write(self, _word.position + Vector2(4.0, -36.0), area.to_upper(), 32, Color(UiStyle.PAPER, arrival))
