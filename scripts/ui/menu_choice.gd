class_name SlantChoice
extends MenuRow
## A setting with a few named values. The marks below the name show how many there are.

const ARROW := 34.0

var options: PackedStringArray
## -1 is a value that none of the options describes.
var value: int = 0

var _otherwise: String


func _init(title: String, sentence: String, names: PackedStringArray, otherwise: String = "") -> void:
	super(title, sentence)
	options = names
	_otherwise = otherwise


func show_value(shown: Variant) -> void:
	value = int(shown)
	queue_redraw()


func turn(way: int) -> void:
	_change(clampi(value + way, 0, options.size() - 1) if value >= 0 else (0 if way < 0 else options.size() - 1))


func _change(wanted: int) -> void:
	if wanted == value:
		return
	value = wanted
	queue_redraw()
	changed.emit()


func _gui_input(event: InputEvent) -> void:
	super(event)
	if event.is_action_pressed(&"ui_accept"):
		_change((value + 1) % options.size())
		accept_event()
	elif event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.pressed and button.button_index == MOUSE_BUTTON_LEFT:
			var box := field()
			if button.position.x < box.position.x + ARROW:
				turn(-1)
			elif button.position.x > box.position.x:
				_change((value + 1) % options.size())
			accept_event()


func _draw_value() -> void:
	var box := field()
	var tone := ink_tone()
	for side: float in [-1.0, 1.0]:
		var tip := Vector2(box.position.x + 4.0 if side < 0.0 else box.end.x - 4.0, HIGH * 0.5)
		var is_open := value < 0 or (value > 0 if side < 0.0 else value < options.size() - 1)
		draw_polyline(PackedVector2Array([
			tip + Vector2(-side * 9.0, -9.0), tip, tip + Vector2(-side * 9.0, 9.0)
		]), Color(tone, 1.0 if is_open else 0.25), 4.0, true)
	var text := options[value] if value >= 0 else _otherwise
	var middle := box.get_center().x
	UiStyle.write(self, Vector2(middle - UiStyle.text_width(text, UiStyle.TEXT) * 0.5, 29.0), text, UiStyle.TEXT, tone)
	var pitch := 26.0
	var start := middle - pitch * options.size() * 0.5
	for index in range(options.size()):
		var mark := Rect2(start + index * pitch + 2.0, 37.0, pitch - 4.0, 4.0)
		UiStyle.fill(self, mark, 1.0, UiStyle.LIME.lerp(UiStyle.INK, _lit) if index == value else Color(tone, 0.25))
