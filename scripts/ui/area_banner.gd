class_name AreaBanner
extends Control
## The name of an area, slid in from the left as the player enters it.

const SHOW_TIME := 3.4
const ENTER_TIME := 0.32
const LEAVE_TIME := 0.28
const LETTERS := 62

var _name: String = ""
var _age: float = SHOW_TIME


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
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


func _draw() -> void:
	var enter := 1.0 - pow(1.0 - clampf(_age / ENTER_TIME, 0.0, 1.0), 4.0)
	# The lettering follows the slab a moment later.
	var follow := 1.0 - pow(1.0 - clampf((_age - 0.09) / ENTER_TIME, 0.0, 1.0), 4.0)
	var leave := pow(clampf((_age - SHOW_TIME + LEAVE_TIME) / LEAVE_TIME, 0.0, 1.0), 3.0)
	var width := UiStyle.text_width(_name, LETTERS) + 190.0
	var gone := -width - 120.0
	var slab_x := lerpf(gone, 0.0, enter - leave)
	var text_x := lerpf(gone, 0.0, follow - leave)
	var top := size.y * 0.17
	var slab := Rect2(slab_x - 60.0, top, width, 92.0)
	UiStyle.slab(self, Rect2(slab.position + Vector2(14.0, 10.0), slab.size), UiStyle.LIME)
	UiStyle.slab(self, slab, UiStyle.INK)
	UiStyle.dots(self, UiStyle.corners(Rect2(slab.end.x - 230.0, top, 230.0, 92.0)), Color(UiStyle.PAPER, 0.16))
	UiStyle.write(self, Vector2(text_x + 62.0, top + 70.0), _name, LETTERS, UiStyle.PAPER)
	var tag := Rect2(text_x + 56.0, top - 30.0, UiStyle.text_width("AREA", 22) + 42.0, 32.0)
	UiStyle.slab(self, tag, UiStyle.PAPER)
	UiStyle.write(self, tag.position + Vector2(20.0, 24.0), "AREA", 22, UiStyle.INK)
	var strip := Rect2(slab_x + 40.0, top + 108.0, width * 0.55, 12.0)
	UiStyle.stripes(self, UiStyle.corners(strip), UiStyle.PAPER, _age * 40.0)
