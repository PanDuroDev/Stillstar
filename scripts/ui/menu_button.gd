class_name SlantButton
extends Button
## A menu entry: a plain word on the ink. Only the chosen one is a shape, a lime slab that
## opens behind it in one stroke. Mouse, keys, and gamepad all choose by focus.

const LETTERS := 34
const HIGH := 52.0
const REACH := 16.0
const SPEED := 10.0

## Moves the drawing sideways while the page slides in.
var slide: float = 0.0:
	set(value):
		slide = value
		queue_redraw()

var _label: String
var _lit: float = 0.0


func _init(label: String = "") -> void:
	_label = label
	name = label.to_pascal_case()
	custom_minimum_size = Vector2(UiStyle.text_width(label, LETTERS) + 110.0, HIGH)
	size = custom_minimum_size
	for style: StringName in [&"normal", &"hover", &"pressed", &"focus", &"disabled", &"hover_pressed"]:
		add_theme_stylebox_override(style, StyleBoxEmpty.new())
	mouse_entered.connect(grab_focus)


func _process(delta: float) -> void:
	var wanted := 1.0 if has_focus() else 0.0
	if _lit != wanted:
		_lit = move_toward(_lit, wanted, delta * SPEED)
		queue_redraw()


func _draw() -> void:
	var push := 1.0 - pow(1.0 - _lit, 3.0)
	var box := Rect2(Vector2(slide, 0.0), size)
	var at := Vector2(box.position.x + 30.0 + push * REACH, HIGH * 0.5 + LETTERS * 0.36)
	if push < 1.0:
		UiStyle.write(self, at, _label, LETTERS, UiStyle.PAPER)
	var lean := HIGH * UiStyle.SLANT
	if box.size.x * push > lean + 2.0:
		var slab := Rect2(box.position, Vector2(box.size.x * push, HIGH))
		if button_pressed:
			slab = slab.grow(-3.0)
		UiStyle.slab(self, slab, UiStyle.LIME)
		UiStyle.stroke(self, Vector2(slab.end.x + 9.0, 0.0), Vector2(slab.end.x + 9.0 - lean, HIGH), 4.0, UiStyle.PAPER)
		UiStyle.write(self, at, _label, LETTERS, Color(UiStyle.INK, push))
