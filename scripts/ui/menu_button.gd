class_name SlantButton
extends Button
## A menu entry: a plain word on the ink. The chosen one grows, leans, and stands on a lime
## slab that opens behind it in one stroke, so it leads without a second look. Mouse, keys, and gamepad all choose by focus.

const HIGH := 56.0
const SPEED := 1.0 / UiStyle.QUICK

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
	custom_minimum_size = Vector2(ListPage.WIDE, HIGH)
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
	var at := slide + UiStyle.INSET
	if push < 0.05:
		UiStyle.write(self, Vector2(at, UiStyle.baseline(0.0, HIGH, UiStyle.LEAD)), _label, UiStyle.LEAD, UiStyle.PAPER)
		return
	var slab := Rect2(slide, 0.0, maxf(size.x * push, HIGH), HIGH)
	if button_pressed:
		slab = slab.grow(-3.0)
	UiStyle.slab(self, slab, UiStyle.LIME)
	var letters := roundi(lerpf(UiStyle.LEAD, UiStyle.size_for(_label, size.x - UiStyle.INSET * 2.0, [UiStyle.TITLE, UiStyle.LEAD], UiStyle.heavy()), push))
	UiStyle.write(self, Vector2(at, UiStyle.baseline(0.0, HIGH, letters)), _label, letters, UiStyle.INK, 0, UiStyle.heavy())
