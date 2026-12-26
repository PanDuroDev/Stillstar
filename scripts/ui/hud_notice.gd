class_name HudNotice
extends HudPart
## One short word about the fight, below the character, where no enemy's bar can be.

const TIME := 0.9
const EXTENT := Vector2(288.0, 48.0)

var _text: String = ""
var _tone := Color.WHITE
var _left: float = 0.0


func _init() -> void:
	super()
	pin(Vector2(0.5, 0.655), Vector2(-EXTENT.x * 0.5, -EXTENT.y * 0.5), EXTENT)


func say(text: String, tone: Color) -> void:
	_text = text
	_tone = tone
	_left = TIME


func update(delta: float) -> void:
	_left = maxf(_left - delta, 0.0)
	visible = _left > 0.0
	presence = 1.0 if visible else 0.0
	if visible:
		queue_redraw()


## A slab that snaps open and thins away.
func _draw() -> void:
	var age := TIME - _left
	var wide := (UiStyle.text_width(_text, UiStyle.LEAD, UiStyle.heavy()) + 64.0) * (1.0 - pow(1.0 - minf(age * 9.0, 1.0), 3.0))
	var high := 44.0 * minf(_left * 7.0, 1.0)
	if high < 6.0 or wide < 40.0:
		return
	var slab := Rect2((EXTENT - Vector2(wide, high)) * 0.5, Vector2(wide, high))
	UiStyle.slab(self, slab, UiStyle.INK)
	var lean := high * UiStyle.SLANT
	UiStyle.stroke(self, Vector2(slab.position.x + lean - 9.0, slab.position.y), Vector2(slab.position.x - 9.0, slab.end.y), 5.0, _tone)
	UiStyle.stroke(self, Vector2(slab.end.x + 9.0, slab.position.y), Vector2(slab.end.x + 9.0 - lean, slab.end.y), 5.0, _tone)
	if high > 36.0 and age > 0.05:
		UiStyle.write(self, Vector2((EXTENT.x - UiStyle.text_width(_text, UiStyle.LEAD, UiStyle.heavy())) * 0.5, EXTENT.y * 0.5 + 10.0), _text, UiStyle.LEAD, _tone, 0, UiStyle.heavy())
