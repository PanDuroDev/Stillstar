class_name QuestBanner
extends AreaBanner
## A task that opens or ends, below the place where areas are named. Several wait in line.

const LOWER := 104.0

var _label: String = ""
var _waiting: Array[Array] = []


func tell(label: String, title: String, sound: StringName) -> void:
	_waiting.append([label, title, sound])


func _process(delta: float) -> void:
	super(delta)
	if visible or _waiting.is_empty() or not is_visible_in_tree() and not (get_parent() as CanvasLayer).visible:
		return
	var next: Array = _waiting.pop_front()
	_label = next[0]
	announce(next[1])
	InterfaceSound.of(self).play(next[2])


func bounds() -> Rect2:
	var box := super()
	box.position.y += LOWER
	return box


func _draw() -> void:
	super()
	if _age > ENTER_TIME * 0.6 and _age < SHOW_TIME - LEAVE_TIME:
		var box := bounds()
		var wide := UiStyle.text_width(_label, UiStyle.SMALL) + 32.0
		var plate := Rect2((size.x - wide) * 0.5, box.position.y - 20.0, wide, UiStyle.KEY)
		UiStyle.slab(self, plate, UiStyle.GOLD)
		UiStyle.write(self, Vector2(plate.position.x + 16.0, UiStyle.baseline(plate.position.y, plate.size.y, UiStyle.SMALL)), _label, UiStyle.SMALL, UiStyle.INK)
