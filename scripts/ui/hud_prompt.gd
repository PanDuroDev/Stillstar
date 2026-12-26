class_name HudPrompt
extends HudPart
## The offer of a talk, with its button, below the character.

const HIGH := 48.0
const EXTENT := Vector2(440.0, HIGH)

var _words: String = ""


func _init() -> void:
	super()
	pin(Vector2(0.5, 0.84), Vector2(-EXTENT.x * 0.5, -HIGH * 0.5), EXTENT)


## An empty text takes the offer back.
func update(delta: float, words: String) -> void:
	if not words.is_empty():
		_words = words
	refresh(delta * 1.6, 0.0 if words.is_empty() else 1.0, [_words, InputGlyph.is_gamepad])


func _draw() -> void:
	var glyph := InputGlyph.draw(null, Vector2.ZERO, &"interact")
	var wide := UiStyle.text_width(_words, UiStyle.TEXT, UiStyle.plain())
	var plate := Rect2((EXTENT.x - glyph - wide - 72.0) * 0.5, 0.0, glyph + wide + 72.0, HIGH)
	UiStyle.slab(self, plate, UiStyle.SHADE)
	UiStyle.blade(self, plate, false, UiStyle.LIME)
	InputGlyph.draw(self, plate.position + Vector2(28.0, (HIGH - UiStyle.KEY) * 0.5), &"interact")
	UiStyle.write(self, plate.position + Vector2(40.0 + glyph, UiStyle.baseline(0.0, HIGH, UiStyle.TEXT)), _words, UiStyle.TEXT, UiStyle.PAPER, 0, UiStyle.plain())
