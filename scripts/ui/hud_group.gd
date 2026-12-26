class_name HudGroup
extends Control
## The parts that stand in one corner and are read together. They come and go as one, towards
## their own corner, because only the group fades; its parts just draw.

## After the reason to be seen has ended, so that a quick change back shows nothing.
const LINGER := 1.0
const TRAVEL := UiStyle.INSET
## On a wider screen than this the corners stay where the eye still reaches them.
const WIDEST := 2.4

## Which corner, in shares of the screen.
var corner := Vector2.ZERO
## How much of the group is there, 0 to 1.
var presence: float = 0.0

var _linger: float = 0.0


func _init(at: Vector2, parts: Array[HudPart]) -> void:
	corner = at
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	for part in parts:
		add_child(part)


## How far the corners move in on a very wide screen.
static func inset_of(screen: Vector2) -> float:
	return maxf((screen.x - screen.y * WIDEST) * 0.5, 0.0)


## `is_aside` takes it away at once, whatever is wanted.
func update(delta: float, is_wanted: bool, is_aside: bool = false) -> void:
	if is_aside:
		hide_now()
		return
	_linger = LINGER if is_wanted else maxf(_linger - delta, 0.0)
	var goal := 1.0 if _linger > 0.0 else 0.0
	presence = move_toward(presence, goal, delta * (HudPart.APPEAR_SPEED if goal > presence else HudPart.LEAVE_SPEED))
	_apply()


## Leaves without a fade.
func hide_now() -> void:
	presence = 0.0
	_linger = 0.0
	_apply()


func _apply() -> void:
	visible = presence > 0.0
	modulate.a = presence
	var inset := inset_of(get_parent_area_size())
	var away := (corner * 2.0 - Vector2.ONE) * TRAVEL * (1.0 - smoothstep(0.0, 1.0, presence))
	offset_left = inset + away.x
	offset_right = -inset + away.x
	offset_top = away.y
	offset_bottom = away.y
