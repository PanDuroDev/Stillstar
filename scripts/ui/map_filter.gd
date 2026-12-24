class_name MapFilter
extends Control
## One line of the legend: a sign, what it stands for, how many are known, and whether the
## map shows them.

signal switched(group: StringName, is_shown: bool)

const HIGH := 40.0
const LETTERS := 21
const SPEED := 11.0

var group: StringName
var is_shown: bool = true
var count: String = ""

var slide: float = 0.0:
	set(value):
		slide = value
		queue_redraw()

var _label: String
var _sign: StringName
var _lit: float = 0.0


func _init(of_group: StringName, label: String, picture: StringName) -> void:
	group = of_group
	_label = label
	_sign = picture
	name = label.to_pascal_case()
	focus_mode = Control.FOCUS_ALL
	size = Vector2(250.0, HIGH)


func _process(delta: float) -> void:
	var wanted := 1.0 if has_focus() else 0.0
	if _lit != wanted:
		_lit = move_toward(_lit, wanted, delta * SPEED)
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	var is_click := button != null and button.pressed and button.button_index == MOUSE_BUTTON_LEFT
	if is_click or event.is_action_pressed(&"ui_accept"):
		is_shown = not is_shown
		queue_redraw()
		switched.emit(group, is_shown)
		accept_event()


func _draw() -> void:
	var lit := 1.0 - pow(1.0 - _lit, 3.0)
	if lit > 0.15:
		UiStyle.slab(self, Rect2(slide, 0.0, size.x * lit, HIGH), UiStyle.PAPER)
	var tone := UiStyle.PAPER.lerp(UiStyle.INK, _lit)
	tone.a = 1.0 if is_shown else 0.4
	var at := Vector2(slide + 32.0, HIGH * 0.5)
	if group == &"pins":
		MapIcon.pin(self, 0, at, 9.0, Color(MapMark.COLORS[1], tone.a))
	else:
		MapIcon.sign_of(self, _sign, at, 9.0, tone)
	UiStyle.write(self, Vector2(slide + 56.0, 27.0), _label, LETTERS, tone)
	var wide := UiStyle.text_width(count, 17, UiStyle.plain())
	UiStyle.write(self, Vector2(slide + size.x - 22.0 - wide, 26.0), count if is_shown else "", 17, tone, 0, UiStyle.plain())
	if not is_shown:
		UiStyle.write(self, Vector2(slide + size.x - 22.0 - UiStyle.text_width("OFF", 17), 26.0), "OFF", 17, tone)
