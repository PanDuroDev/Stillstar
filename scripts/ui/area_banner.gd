class_name AreaBanner
extends Control
## The name of an area as the player enters it: a slab opens from the middle of the
## upper third, the name on it, and both are gone after a moment.

const SHOW_TIME := 3.2
const ENTER_TIME := UiStyle.LONG
const LEAVE_TIME := UiStyle.SHORT
const HIGH := 64.0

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
	var wide := UiStyle.text_width(_name, UiStyle.TITLE, UiStyle.heavy()) + 112.0
	return Rect2((size.x - wide) * 0.5, size.y * 0.15, wide, HIGH)


func _draw() -> void:
	var enter := 1.0 - pow(1.0 - clampf(_age / ENTER_TIME, 0.0, 1.0), 4.0)
	var leave := pow(clampf((_age - SHOW_TIME + LEAVE_TIME) / LEAVE_TIME, 0.0, 1.0), 2.0)
	var box := bounds()
	var slab := Rect2(box.get_center() - box.size * Vector2(enter, 1.0 - leave) * 0.5, box.size * Vector2(enter, 1.0 - leave))
	if slab.size.y < 4.0 or slab.size.x < slab.size.y:
		return
	UiStyle.slab(self, slab, UiStyle.SHADE)
	UiStyle.blade(self, slab, false, UiStyle.LIME)
	if leave <= 0.0 and enter > 0.6:
		# The name comes to rest a little after the slab that carries it.
		var place := Vector2(box.position.x + 56.0 - (1.0 - enter) * 80.0, UiStyle.baseline(box.position.y, HIGH, UiStyle.TITLE))
		UiStyle.write(self, place, _name, UiStyle.TITLE, Color(UiStyle.PAPER, (enter - 0.6) * 2.5), 0, UiStyle.heavy())
