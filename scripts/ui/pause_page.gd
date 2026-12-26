class_name PausePage
extends ListPage
## The game stands still behind the list. The name of the place stands above the headline, and
## below the list what the followed task wants next.

## Where the player is.
var area: String = "":
	set(value):
		area = value
		kicker = value.to_upper()


func _init() -> void:
	super(["PAUSED"], [
		["RESUME", &"resume"], ["MAP", &"map"], ["TASKS", &"tasks"], ["CONTROLS", &"controls"], ["SETTINGS", &"settings"], ["QUIT", &"quit"],
	])


func hints() -> Array[Array]:
	return [[[&"ui_accept"], "Select"], [[&"pause_game"], "Resume"]]


func task_box() -> Rect2:
	var top := LIST + SlantButton.HIGH * _entries.size() + UiStyle.INSET
	return Rect2(UiStyle.LEFT, top, 384.0, 72.0)


func _draw() -> void:
	super()
	var story := StoryDirector.of(self)
	var words := HudQuest.words_of(story) if story != null else PackedStringArray(["", ""])
	if words[1].is_empty():
		return
	var box := task_box()
	var room := box.size.x - UiStyle.INSET
	draw_rect(Rect2(box.position, Vector2(box.size.x, 1.0)), Color(UiStyle.PAPER, 0.3 * arrival))
	UiStyle.rimmed(self, HudMinimap.diamond(box.position + Vector2(8.0, 25.0), 6.0), Color(UiStyle.GOLD, arrival))
	UiStyle.write(self, box.position + Vector2(UiStyle.INSET, 32.0), UiStyle.trim(words[0].to_upper(), room, UiStyle.SMALL), UiStyle.SMALL, Color(UiStyle.GOLD, arrival))
	UiStyle.write(self, box.position + Vector2(UiStyle.INSET, 62.0), UiStyle.trim(words[1], room, UiStyle.TEXT, UiStyle.plain()), UiStyle.TEXT, Color(UiStyle.PAPER, arrival), 0, UiStyle.plain())
