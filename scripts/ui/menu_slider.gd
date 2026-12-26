class_name SlantSlider
extends MenuRow
## A setting between two numbers, with a bar.

const TEXT_WIDTH := 84.0

var value: float = 0.0

var _lowest: float
var _highest: float
var _step: float
var _format: Callable
var _is_dragged: bool = false


## `format` turns the value into the text at the right.
func _init(title: String, sentence: String, limits: Vector2, step: float, format: Callable) -> void:
	super(title, sentence)
	_lowest = limits.x
	_highest = limits.y
	_step = step
	_format = format


func show_value(shown: Variant) -> void:
	value = shown
	queue_redraw()


func turn(way: int) -> void:
	_change(value + way * _step)


func _change(wanted: float) -> void:
	var next := clampf(snappedf(wanted, _step), _lowest, _highest)
	if is_equal_approx(next, value):
		return
	value = next
	queue_redraw()
	changed.emit()


func _bar() -> Rect2:
	var box := field()
	return Rect2(box.position.x, HIGH * 0.5 - 7.0, box.size.x - TEXT_WIDTH, 14.0)


func _gui_input(event: InputEvent) -> void:
	super(event)
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var button := event as InputEventMouseButton
		_is_dragged = button.pressed and button.position.x > _bar().position.x - 20.0
		if _is_dragged:
			_drag_to(button.position.x)
		accept_event()
	elif event is InputEventMouseMotion and _is_dragged:
		_drag_to((event as InputEventMouseMotion).position.x)


func _drag_to(x: float) -> void:
	var bar := _bar()
	_change(lerpf(_lowest, _highest, clampf((x - bar.position.x) / bar.size.x, 0.0, 1.0)))


func _draw_value() -> void:
	var bar := _bar()
	var share := inverse_lerp(_lowest, _highest, value)
	var line := Rect2(bar.position + Vector2(0.0, 4.0), Vector2(bar.size.x, 6.0))
	UiStyle.fill(self, line, 1.0, Color(ink_tone(), 0.28))
	UiStyle.fill(self, line, share, UiStyle.LIME.lerp(UiStyle.INK, _lit))
	var x := bar.position.x + (bar.size.x - 12.0) * share
	UiStyle.slab(self, Rect2(x, HIGH * 0.5 - 13.0, 14.0, 26.0), ink_tone())
	var text: String = _format.call(value)
	UiStyle.write(self, Vector2(field().end.x - UiStyle.text_width(text, UiStyle.TEXT), UiStyle.baseline(0.0, HIGH, UiStyle.TEXT)), text, UiStyle.TEXT, ink_tone())
