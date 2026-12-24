class_name SlantButton
extends Button
## A leaning menu entry. The chosen one turns lime and slides out; mouse, keys, and gamepad
## all choose by focus, so only one is ever lit.

const REACH := 26.0

## Moves the drawing sideways while the page slides in.
var slide: float = 0.0:
	set(value):
		slide = value
		queue_redraw()

var _label: String
var _number: int
var _lit: float = 0.0


func _init(label: String = "", number: int = 0) -> void:
	_label = label
	_number = number
	custom_minimum_size = Vector2(430.0, 62.0)
	size = custom_minimum_size
	for style: StringName in [&"normal", &"hover", &"pressed", &"focus", &"disabled", &"hover_pressed"]:
		add_theme_stylebox_override(style, StyleBoxEmpty.new())
	mouse_entered.connect(grab_focus)


func _process(delta: float) -> void:
	var wanted := 1.0 if has_focus() else 0.0
	if _lit == wanted:
		return
	_lit = move_toward(_lit, wanted, delta * 9.0)
	queue_redraw()


func _draw() -> void:
	var push := 1.0 - pow(1.0 - _lit, 3.0)
	var rect := Rect2(Vector2(slide + push * REACH, 0.0), size)
	if button_pressed and not toggle_mode:
		rect = rect.grow(-3.0)
	UiStyle.slab(self, Rect2(rect.position + Vector2(7.0, 7.0), rect.size), Color(0.0, 0.0, 0.0, 0.45))
	UiStyle.slab(self, rect, UiStyle.INK.lerp(UiStyle.LIME, push))
	if push < 1.0:
		UiStyle.outline(self, rect, Color(UiStyle.PAPER, 0.35 * (1.0 - push)), 2.0)
	# A white tab carries the number and turns to ink when the entry is lit.
	var tab := Rect2(rect.position, Vector2(74.0, rect.size.y))
	UiStyle.slab(self, tab, UiStyle.PAPER.lerp(UiStyle.INK, push))
	var number_tone := UiStyle.INK.lerp(UiStyle.LIME, push)
	UiStyle.write(self, rect.position + Vector2(22.0, 42.0), "%02d" % _number, 26, number_tone)
	var tone := UiStyle.PAPER.lerp(UiStyle.INK, push)
	UiStyle.write(self, rect.position + Vector2(94.0, 44.0), _label, 34, tone)
	if toggle_mode:
		var state := "ON" if button_pressed else "OFF"
		var place := rect.end - Vector2(UiStyle.text_width(state, 30) + 44.0, 19.0)
		UiStyle.write(self, place, state, 30, tone)
	elif push > 0.0:
		var tip := rect.end - Vector2(46.0, rect.size.y * 0.5)
		for step in range(2):
			var at := tip + Vector2(step * 13.0 - 6.0, 0.0)
			draw_polyline(PackedVector2Array([
				at + Vector2(-7.0, -10.0), at + Vector2(3.0, 0.0), at + Vector2(-7.0, 10.0)
			]), Color(UiStyle.INK, push), 5.0, true)
