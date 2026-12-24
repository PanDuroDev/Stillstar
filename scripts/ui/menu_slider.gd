class_name SlantSlider
extends Range
## A leaning setting with a bar. Left and right change it, and so does dragging.

const BAR_LEFT := 380.0
const BAR_RIGHT := 130.0

var slide: float = 0.0:
	set(value_now):
		slide = value_now
		queue_redraw()

var _label: String
var _format: Callable
var _lit: float = 0.0
var _is_dragged: bool = false


## `format` turns the value into the text at the right.
func _init(label: String = "", lowest: float = 0.0, highest: float = 1.0, format := Callable()) -> void:
	_label = label
	_format = format
	min_value = lowest
	max_value = highest
	step = 0.05
	focus_mode = Control.FOCUS_ALL
	custom_minimum_size = Vector2(860.0, 62.0)
	size = custom_minimum_size
	mouse_entered.connect(grab_focus)
	value_changed.connect(func(_value: float) -> void: queue_redraw())


func _process(delta: float) -> void:
	var wanted := 1.0 if has_focus() else 0.0
	if _lit != wanted:
		_lit = move_toward(_lit, wanted, delta * 9.0)
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_left", true):
		value -= step
		accept_event()
	elif event.is_action_pressed("ui_right", true):
		value += step
		accept_event()
	elif event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_LEFT:
			_is_dragged = button.pressed
			if button.pressed:
				_drag_to(button.position.x)
			accept_event()
	elif event is InputEventMouseMotion and _is_dragged:
		_drag_to((event as InputEventMouseMotion).position.x)


func _drag_to(x: float) -> void:
	var width := size.x - BAR_LEFT - BAR_RIGHT
	value = lerpf(min_value, max_value, clampf((x - BAR_LEFT) / width, 0.0, 1.0))


func _draw() -> void:
	var rect := Rect2(Vector2(slide, 0.0), size)
	UiStyle.slab(self, rect, UiStyle.INK.lerp(UiStyle.PAPER, _lit))
	UiStyle.outline(self, rect, Color(UiStyle.PAPER, 0.35), 2.0)
	var tone := UiStyle.PAPER.lerp(UiStyle.INK, _lit)
	UiStyle.write(self, rect.position + Vector2(38.0, 42.0), _label, 28, tone)
	var width := size.x - BAR_LEFT - BAR_RIGHT
	var bar := Rect2(rect.position + Vector2(BAR_LEFT, 22.0), Vector2(width, 18.0))
	UiStyle.slab(self, bar, Color(0.3, 0.3, 0.34).lerp(Color(0.74, 0.74, 0.72), _lit))
	var filled := maxf(width * ratio, 8.0)
	UiStyle.slab(self, Rect2(bar.position, Vector2(filled, 18.0)), UiStyle.LIME.lerp(UiStyle.INK, _lit))
	UiStyle.slab(self, Rect2(bar.position + Vector2(filled - 14.0, -8.0), Vector2(20.0, 34.0)), UiStyle.PAPER.lerp(UiStyle.LIME, _lit))
	if _lit > 0.0:
		UiStyle.outline(self, Rect2(bar.position + Vector2(filled - 14.0, -8.0), Vector2(20.0, 34.0)), Color(UiStyle.INK, _lit), 2.0)
	var text: String = _format.call(value) if _format.is_valid() else str(value)
	UiStyle.write(self, Vector2(rect.end.x - BAR_RIGHT + 24.0, 42.0), text, 26, tone)
