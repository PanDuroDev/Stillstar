class_name EffectScreen
extends CanvasLayer
## What great moments do to the whole picture, and the guard of its flashes: never more than
## three large ones within a second, and fewer or none when the player asks for that.

const SHADER := preload("res://resources/shaders/screen_impact.gdshader")
const MOST_FLASHES := 3
const FLASH_WINDOW := 1.0
## The drawing in ink lasts only this long.
const DRAWING_TIME := 0.06

## The setting FLASHES from 0 to 1. At 0 the picture never turns into a drawing.
static var flashes: float = 1.0

var _sheet := ColorRect.new()
var _material := ShaderMaterial.new()
var _lines: float = 0.0
var _seconds: float = 1.0
var _left: float = 0.0
var _drawing_left: float = 0.0
var _slow: float = 0.0
var _slow_left: float = 0.0
var _clock: float = 0.0
var _flashed_at: Array[float] = []


func _init() -> void:
	layer = 0
	var ink := EffectPalette.tone(&"sword")
	_material.shader = SHADER
	_material.set_shader_parameter(&"dark", ink.dark)
	_material.set_shader_parameter(&"light", ink.core)
	_material.set_shader_parameter(&"slow_color", EffectPalette.tone(&"dash").base)
	_sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sheet.material = _material
	_sheet.visible = false
	add_child(_sheet)


## Slanted strokes at the rim of the picture.
func strokes(amount: float, seconds: float) -> void:
	var wanted := amount * lerpf(0.5, 1.0, flashes)
	if wanted >= _lines * _left / _seconds:
		_lines = wanted
		_seconds = seconds
		_left = seconds
	_sheet.visible = true


## Turns the picture into ink for an instant. False when it would flash too often.
func drawing() -> bool:
	if not may_flash():
		return false
	_drawing_left = DRAWING_TIME
	_sheet.visible = true
	return true


## Cools the rim of the picture while time is slowed.
func slow(seconds: float) -> void:
	_slow_left = seconds
	_sheet.visible = true


func stop_slow() -> void:
	_slow_left = minf(_slow_left, 0.0)


## Asks for one large flash, and counts it when it is allowed.
func may_flash() -> bool:
	while not _flashed_at.is_empty() and _clock - _flashed_at[0] >= FLASH_WINDOW:
		_flashed_at.pop_front()
	if flashes <= 0.0 or _flashed_at.size() >= roundi(MOST_FLASHES * flashes):
		return false
	_flashed_at.append(_clock)
	return true


func is_playing() -> bool:
	return _sheet.visible


func _process(delta: float) -> void:
	_clock += delta
	if not _sheet.visible:
		return
	_left = maxf(_left - delta, 0.0)
	_slow_left -= delta
	_slow = move_toward(_slow, 1.0 if _slow_left > 0.0 else 0.0, delta * 5.0)
	_material.set_shader_parameter(&"lines", _lines * _left / _seconds)
	_material.set_shader_parameter(&"impact", flashes if _drawing_left > 0.0 else 0.0)
	_material.set_shader_parameter(&"slow", _slow)
	_material.set_shader_parameter(&"aspect", _sheet.size.x / maxf(_sheet.size.y, 1.0))
	_sheet.visible = _left > 0.0 or _drawing_left > 0.0 or _slow > 0.0
	_drawing_left = maxf(_drawing_left - delta, 0.0)
