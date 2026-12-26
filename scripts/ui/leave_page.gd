class_name LeavePage
extends ListPage
## Asks once before the game closes, because the place in the world is not kept.


func _init() -> void:
	super(["LEAVE?"], [["STAY", &"back"], ["QUIT THE GAME", &"leave"]])
	kicker = "Your place in the world is not kept."
