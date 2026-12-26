class_name EffectScreen
extends CanvasLayer
## What great moments do to the whole picture. One moment shows at a time, and a greater one
## takes the place of a smaller. It also guards the flashes: never more than three changes of the
## picture within a second, and fewer or none when the player asks for that.
##
## Two sheets: the edges are only painted over the picture; the drawing in ink, the split, and
## the glass of held time read the picture, which costs more. Each is off while it shows nothing.

## The last blow of an ultimate or the fall of a leader fills the picture for this long. The
## interface may step aside.
signal great_moment(seconds: float)

## In the order of their importance.
enum Moment { DASH, BLAST, LANDING, STRIKE, HEAL, SHOT, GATHER, BREAK, BOSS, PARRY, FINISH, HURT }
## How the edges are drawn; screen_edges.gdshader knows the same numbers.
enum Form { NONE, STROKES, SPLINTERS, FALL, SPIKES, CORNERS, BLADES, RISE, INWARDS }

const EDGES := preload("res://resources/shaders/screen_edges.gdshader")
const IMPACT := preload("res://resources/shaders/screen_impact.gdshader")
const MOST_FLASHES := 3
const FLASH_WINDOW := 1.0
## The drawing in ink lasts only this long, and the picture stays split a little longer.
const DRAWING_TIME := 0.06
const SPLIT_TIME := 0.2
## From this moment on, one may take the last of the three changes in a second.
const FIRST_GREAT := Moment.BOSS
## Beats in a second while the health is low.
const LOW_BEATS := 0.8

## Form and seconds of each.
const MOMENTS: Dictionary[Moment, Array] = {
	Moment.DASH: [Form.STROKES, 0.22],
	Moment.BLAST: [Form.STROKES, 0.26],
	Moment.LANDING: [Form.FALL, 0.28],
	Moment.STRIKE: [Form.STROKES, 0.26],
	Moment.HEAL: [Form.RISE, 0.9],
	Moment.SHOT: [Form.SPIKES, 0.18],
	Moment.GATHER: [Form.INWARDS, 0.4],
	Moment.BREAK: [Form.CORNERS, 0.3],
	Moment.BOSS: [Form.BLADES, 1.1],
	Moment.PARRY: [Form.CORNERS, 0.3],
	Moment.FINISH: [Form.STROKES, 0.34],
	Moment.HURT: [Form.SPLINTERS, 0.42],
}

## The setting FLASHES from 0 to 1. At 0 the picture never turns into a drawing or splits.
static var flashes: float = 1.0

## The player's health from 0 to 1; below HudVitals.LOW the edges beat.
var life: float = 1.0

var _edges := _sheet_of(EDGES)
var _impact := _sheet_of(IMPACT)
var _moment := Moment.DASH
var _seconds: float = 1.0
var _left: float = 0.0
var _drawing_left: float = 0.0
var _split_left: float = 0.0
var _slow: float = 0.0
var _slow_left: float = 0.0
var _low: float = 0.0
var _beat: float = 0.0
var _clock: float = 0.0
var _flashed_at: Array[float] = []


func _init() -> void:
	layer = 0
	add_child(_impact)
	add_child(_edges)
	var wound := EffectPalette.tone(EffectPalette.WOUND)
	_edges.material.set_shader_parameter(&"low_color", wound.base)
	_edges.material.set_shader_parameter(&"low_dark", wound.dark)
	_impact.material.set_shader_parameter(&"slow_color", EffectPalette.tone(&"dash").base)
	_paint(EffectPalette.tone(&"sword"))


## Shows a moment in the colours of its owner. `side` is where it came from on the screen, x to
## the right and y ahead. False when a greater one is showing or there were too many.
func play(moment: Moment, tone: EffectTone, side := Vector2.ZERO, power: float = 1.0) -> bool:
	if _left > 0.0 and moment < _moment or not _may_change(moment):
		return false
	_moment = moment
	_seconds = MOMENTS[moment][1]
	_left = _seconds
	_paint(tone)
	_edges.material.set_shader_parameter(&"form", MOMENTS[moment][0])
	_edges.material.set_shader_parameter(&"side", side)
	_edges.material.set_shader_parameter(&"power", clampf(power, 0.0, 1.0))
	_edges.material.set_shader_parameter(&"grain", randf() * 40.0)
	_edges.visible = true
	return true


## The last blow of an ultimate: ink for an instant, and the picture is cut along the blow.
func finish(tone: EffectTone, turn: float) -> void:
	if not play(Moment.FINISH, tone):
		return
	great_moment.emit(_seconds)
	if flashes <= 0.0:
		return
	_impact.material.set_shader_parameter(&"turn", turn)
	_drawing_left = DRAWING_TIME
	_split_left = SPLIT_TIME
	_impact.visible = true


## Cracks the rim of the picture like glass while time is slowed.
func slow(seconds: float) -> void:
	_slow_left = seconds
	_impact.visible = true


func stop_slow() -> void:
	_slow_left = minf(_slow_left, 0.0)


func is_drawing() -> bool:
	return _drawing_left > 0.0


## Asks for one large flash, and counts it when it is allowed.
func may_flash() -> bool:
	return flashes > 0.0 and _take_turn(roundi(MOST_FLASHES * flashes))


func is_playing() -> bool:
	return _edges.visible or _impact.visible


## Shows both sheets without a picture, so that the first great moment waits for no shader.
func warm_up() -> void:
	_edges.visible = true
	_impact.visible = true


## A point of the world as a side for `play`.
func side_of(point: Vector3) -> Vector2:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return Vector2.ZERO
	var way := camera.global_basis.inverse() * (point - camera.global_position)
	return Vector2(way.x, -way.z).normalized()


func _may_change(moment: Moment) -> bool:
	return _take_turn(MOST_FLASHES if moment >= FIRST_GREAT else MOST_FLASHES - 1)


func _take_turn(most: int) -> bool:
	while not _flashed_at.is_empty() and _clock - _flashed_at[0] >= FLASH_WINDOW:
		_flashed_at.pop_front()
	if _flashed_at.size() >= most:
		return false
	_flashed_at.append(_clock)
	return true


func _process(delta: float) -> void:
	_clock += delta
	var is_low := life > 0.0 and life < HudVitals.LOW
	_low = move_toward(_low, 1.0 if is_low else 0.0, delta * 3.0)
	_beat = fmod(_beat + delta * LOW_BEATS, 1.0) if is_low else 0.0
	_left = maxf(_left - delta, 0.0)
	_edges.visible = _left > 0.0 or _low > 0.0
	if _edges.visible:
		var paint := _edges.material as ShaderMaterial
		if _left <= 0.0:
			paint.set_shader_parameter(&"form", Form.NONE)
		paint.set_shader_parameter(&"progress", 1.0 - _left / _seconds)
		paint.set_shader_parameter(&"strength", lerpf(0.5, 1.0, flashes))
		paint.set_shader_parameter(&"low", _low)
		paint.set_shader_parameter(&"beat", _beat)
		paint.set_shader_parameter(&"aspect", _aspect())
	if not _impact.visible:
		return
	_slow_left -= delta
	_slow = move_toward(_slow, 1.0 if _slow_left > 0.0 else 0.0, delta * 6.0)
	_impact.material.set_shader_parameter(&"impact", flashes if _drawing_left > 0.0 else 0.0)
	_impact.material.set_shader_parameter(&"split", flashes * _split_left / SPLIT_TIME)
	_impact.material.set_shader_parameter(&"slow", _slow)
	_impact.material.set_shader_parameter(&"aspect", _aspect())
	_impact.visible = _drawing_left > 0.0 or _split_left > 0.0 or _slow > 0.0
	_drawing_left = maxf(_drawing_left - delta, 0.0)
	_split_left = maxf(_split_left - delta, 0.0)


func _aspect() -> float:
	return _edges.size.x / maxf(_edges.size.y, 1.0)


func _paint(tone: EffectTone) -> void:
	for sheet: ColorRect in [_edges, _impact]:
		sheet.material.set_shader_parameter(&"base", tone.base)
		sheet.material.set_shader_parameter(&"core", tone.core)
		sheet.material.set_shader_parameter(&"dark", tone.dark)


static func _sheet_of(shader: Shader) -> ColorRect:
	var sheet := ColorRect.new()
	sheet.material = ShaderMaterial.new()
	(sheet.material as ShaderMaterial).shader = shader
	sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sheet.visible = false
	return sheet
