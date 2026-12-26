class_name MenuRow
extends Control
## One setting: its name at the left and what it is set to at the right. Left and right
## change it, held down they keep changing it, and so does the mouse.

## The player changed it.
signal changed

const HIGH := 48.0
const SPEED := 1.0 / UiStyle.QUICK
const REPEAT_DELAY := 0.4
const REPEAT_TIME := 0.07
## Where the right half starts, as a share of the width.
const SPLIT := 0.5

var slide: float = 0.0:
	set(value):
		slide = value
		queue_redraw()
var label: String
## One sentence shown while the row is chosen.
var help: String

var _lit: float = 0.0
var _held: float = 0.0


func _init(title: String = "", sentence: String = "") -> void:
	label = title
	help = sentence
	name = title.to_pascal_case()
	focus_mode = Control.FOCUS_ALL
	custom_minimum_size = Vector2(400.0, HIGH)
	mouse_entered.connect(grab_focus)


## Moves the setting one step; -1 is left and 1 is right.
func turn(_way: int) -> void:
	pass


## The part of the row that shows and changes the value.
func field() -> Rect2:
	return Rect2(size.x * SPLIT, 0.0, size.x * (1.0 - SPLIT) - UiStyle.INSET, HIGH)


func _process(delta: float) -> void:
	var wanted := 1.0 if has_focus() else 0.0
	if _lit != wanted:
		_lit = move_toward(_lit, wanted, delta * SPEED)
		queue_redraw()
	var way := roundi(Input.get_axis(&"ui_left", &"ui_right"))
	if not has_focus() or way == 0 or not is_visible_in_tree():
		_held = 0.0
		return
	_held += delta
	if _held > REPEAT_DELAY:
		_held -= REPEAT_TIME
		turn(way)


func _gui_input(event: InputEvent) -> void:
	for way: int in [-1, 1]:
		var action := &"ui_left" if way < 0 else &"ui_right"
		if event.is_action(action):
			if event.is_action_pressed(action):
				turn(way)
			accept_event()


func ink_tone() -> Color:
	return UiStyle.PAPER.lerp(UiStyle.INK, _lit)


## A hairline parts the rows; the chosen one stands on white.
func _draw() -> void:
	var lit := 1.0 - pow(1.0 - _lit, 3.0)
	draw_rect(Rect2(slide + UiStyle.INSET, HIGH - 1.0, size.x - UiStyle.INSET, 1.0), Color(UiStyle.PAPER, 0.16))
	if lit > 0.05:
		UiStyle.slab(self, Rect2(slide, 0.0, maxf(size.x * lit, HIGH), HIGH), UiStyle.PAPER)
		UiStyle.stroke(self, Vector2(slide + HIGH * UiStyle.SLANT - 9.0, 0.0), Vector2(slide - 9.0, HIGH), 5.0, UiStyle.LIME)
	UiStyle.write(self, Vector2(slide + UiStyle.INSET, UiStyle.baseline(0.0, HIGH, UiStyle.TEXT)), UiStyle.trim(label, _label_room(), UiStyle.TEXT), UiStyle.TEXT, ink_tone())
	draw_set_transform(Vector2(slide, 0.0))
	_draw_value()
	draw_set_transform(Vector2.ZERO)


## The name ends before the value begins.
func _label_room() -> float:
	return size.x * SPLIT - UiStyle.INSET * 1.5


func _draw_value() -> void:
	pass
