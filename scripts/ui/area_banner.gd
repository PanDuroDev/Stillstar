class_name AreaBanner
extends Control
## The name of an area as the player enters it: a stroke crosses the upper left, the name
## opens along it, and both are gone after a moment.

const SHOW_TIME := 3.2
const ENTER_TIME := 0.3
const LEAVE_TIME := 0.25
const LETTERS := 48
const LEFT := 64.0

var _name: String = ""
var _age: float = SHOW_TIME


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func announce(area: String) -> void:
	if area.is_empty():
		return
	_name = area.to_upper()
	_age = 0.0
	visible = true


func _process(delta: float) -> void:
	if not visible:
		return
	_age += delta
	visible = _age < SHOW_TIME
	queue_redraw()


## Where the banner is drawn while it is whole.
func bounds() -> Rect2:
	return Rect2(0.0, size.y * 0.15, LEFT + UiStyle.text_width(_name, LETTERS) + 70.0, 72.0)


func _draw() -> void:
	var enter := 1.0 - pow(1.0 - clampf(_age / ENTER_TIME, 0.0, 1.0), 4.0)
	var follow := 1.0 - pow(1.0 - clampf((_age - 0.08) / ENTER_TIME, 0.0, 1.0), 4.0)
	var leave := pow(clampf((_age - SHOW_TIME + LEAVE_TIME) / LEAVE_TIME, 0.0, 1.0), 2.0)
	var box := bounds()
	var high := box.size.y * (1.0 - leave)
	var lean := high * UiStyle.SLANT
	var wide := box.size.x * enter
	var top := box.get_center().y - high * 0.5
	if high < 4.0:
		return
	draw_colored_polygon(PackedVector2Array([
		Vector2(0.0, top), Vector2(maxf(wide, lean + 1.0), top), Vector2(maxf(wide - lean, 1.0), top + high), Vector2(0.0, top + high)
	]), Color(UiStyle.INK, 0.9))
	UiStyle.stroke(self, Vector2(wide + 14.0, top), Vector2(wide + 14.0 - lean, top + high), 5.0, UiStyle.LIME)
	if leave <= 0.0:
		var place := Vector2(LEFT - (1.0 - follow) * 90.0, box.position.y + 53.0)
		UiStyle.write(self, place, _name, LETTERS, Color(UiStyle.PAPER, follow))
