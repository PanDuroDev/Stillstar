class_name MenuReset
extends MenuRow
## A row that does one thing when it is accepted.


func _gui_input(event: InputEvent) -> void:
	super(event)
	var is_click := event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT
	if event.is_action_pressed(&"ui_accept") or is_click and event.is_pressed():
		changed.emit()
		accept_event()


func _draw_value() -> void:
	if _lit > 0.0 and has_focus():
		var wide := InputGlyph.draw(null, Vector2.ZERO, &"ui_accept")
		InputGlyph.draw(self, Vector2(field().end.x - wide, (HIGH - UiStyle.KEY) * 0.5), &"ui_accept")
