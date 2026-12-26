class_name CutWord
extends Control
## A headline cut in two by one stroke: the halves come from both sides and meet with a thin
## seam, and the blade leaves a lime point at the end. Every letter stays whole enough to be
## read at once. It is the mark of this interface, so each screen has only one.

const CUT := preload("res://resources/shaders/ui_cut.gdshader")
## The stroke rises gently to the right.
const ANGLE := -0.07
const SHIFT := 0.045
const GAP := 0.03
## How far apart the halves start, in letters.
const FAR := 1.1

var lines: PackedStringArray
var letters: int = UiStyle.GREAT:
	set(value):
		letters = value
		_arrange()
## 0 is the moment of the cut, 1 is the word at rest.
var open: float = 1.0:
	set(value):
		open = value
		_arrange()

var _halves: Array[Control] = []


func _init(words: PackedStringArray = [], size_of_letters: int = UiStyle.GREAT) -> void:
	lines = words
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side: float in [-1.0, 1.0]:
		var half := Control.new()
		half.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var material_of_half := ShaderMaterial.new()
		material_of_half.shader = CUT
		half.material = material_of_half
		half.draw.connect(_write_on.bind(half))
		add_child(half)
		_halves.append(half)
	letters = size_of_letters


func line_height() -> float:
	return letters * 0.86


func _arrange() -> void:
	var width := 0.0
	for line in lines:
		width = maxf(width, UiStyle.text_width(line, letters, UiStyle.heavy()))
	size = Vector2(width, line_height() * lines.size() + letters * 0.1)
	var along := Vector2.from_angle(ANGLE)
	var across := Vector2(-along.y, along.x)
	# The stroke crosses the last line, a little below the middle of its letters.
	var point := Vector2(width * 0.5, line_height() * (lines.size() - 0.42))
	for index in range(_halves.size()):
		var side := -1.0 if index == 0 else 1.0
		var half := _halves[index]
		half.position = (along * -side * lerpf(FAR, SHIFT, open) * 0.5 + across * side * GAP * 0.5) * letters
		var cut := half.material as ShaderMaterial
		cut.set_shader_parameter(&"line_point", point)
		cut.set_shader_parameter(&"line_normal", across * side)
		half.queue_redraw()
	queue_redraw()


func _write_on(half: Control) -> void:
	for index in range(lines.size()):
		UiStyle.write(half, Vector2(0.0, line_height() * (index + 0.86)), lines[index], letters, UiStyle.PAPER, 0, UiStyle.heavy())


## The blade leaves the word at its right side.
func _draw() -> void:
	if open <= 0.0 or lines.is_empty():
		return
	var along := Vector2.from_angle(ANGLE)
	var middle := Vector2(size.x * 0.5, line_height() * (lines.size() - 0.42))
	var last := UiStyle.text_width(lines[-1], letters, UiStyle.heavy())
	var from := middle + along * (last - size.x * 0.5 + letters * 0.06)
	var tip := from + along * letters * 0.62 * open
	draw_colored_polygon(PackedVector2Array([
		from + Vector2(0.0, -letters * 0.035), tip, from + Vector2(0.0, letters * 0.035)
	]), UiStyle.LIME)
