class_name LeavePage
extends ListPage
## Asks once before the game closes, because the place in the world is not kept.


func _init() -> void:
	super(["LEAVE?"], 128, [["STAY", &"back"], ["QUIT THE GAME", &"leave"]])
	share = 0.4


func _head_room() -> float:
	return 52.0


func _draw() -> void:
	super()
	UiStyle.write(
		self, _word.position + Vector2(4.0, -24.0), "Your place in the world is not kept.", 22,
		Color(UiStyle.PAPER, arrival), 0, UiStyle.plain()
	)
