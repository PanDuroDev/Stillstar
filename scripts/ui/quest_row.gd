class_name QuestRow
extends MenuRow
## One task in the list. Pressing it makes it the one that is followed.

signal picked

var quest: StoryQuest
var is_followed: bool = false:
	set(value):
		is_followed = value
		queue_redraw()


func _init(of: StoryQuest) -> void:
	super(DialogueBook.shared().text(of.title()).to_upper())
	quest = of
	# The list gives the width.
	custom_minimum_size.x = 0.0


func _gui_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if event.is_action_pressed(&"ui_accept") or button != null and button.pressed and button.button_index == MOUSE_BUTTON_LEFT:
		picked.emit()
		accept_event()


## Only the sign of the followed one stands at the right.
func _label_room() -> float:
	return size.x - UiStyle.INSET * 3.0


func _draw_value() -> void:
	if is_followed:
		UiStyle.rimmed(self, HudMinimap.diamond(Vector2(size.x - 24.0, HIGH * 0.5), 8.0), UiStyle.GOLD)
