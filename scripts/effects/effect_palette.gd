class_name EffectPalette
extends Resource
## The one place that holds the colours of all effects: resources/effects/palette.tres.

const FILE := "res://resources/effects/palette.tres"
## Hues in degrees that only the two warnings use, and the answer to the golden one. A weak
## colour of the same hue, such as sand, is no warning.
const GOLD_HUES := Vector2(20.0, 62.0)
const RED_HUES := Vector2(338.0, 380.0)
const LEAST_SATURATION := 0.45
const WARNINGS: Array[StringName] = [&"parry", &"dodge"]
## The red of the player's own health. It lies only at the edges of the screen, never in the world.
const WOUND := &"wound"

static var _shared: EffectPalette

@export var tones: Dictionary[StringName, EffectTone]


static func shared() -> EffectPalette:
	if _shared == null:
		_shared = load(FILE) as EffectPalette
	return _shared


## The colours of a weapon, an enemy, or a moment; plain grey ones for a name nobody knows.
static func tone(id: StringName) -> EffectTone:
	var palette := shared()
	return palette.tones.get(id, palette.tones[&"plain"])


static func has(id: StringName) -> bool:
	return shared().tones.has(id)


## Whether a colour could be taken for a warning.
static func is_reserved(color: Color) -> bool:
	if color.s < LEAST_SATURATION or color.v < 0.35:
		return false
	var hue := color.h * 360.0
	return (hue >= GOLD_HUES.x and hue <= GOLD_HUES.y) or hue >= RED_HUES.x or hue <= RED_HUES.y - 360.0


func problems() -> PackedStringArray:
	var found := PackedStringArray()
	for id in tones:
		if tones[id] == null:
			found.append("%s has no colours" % id)
			continue
		for problem in tones[id].problems():
			found.append("%s: %s" % [id, problem])
		if id not in WARNINGS and id != WOUND and (is_reserved(tones[id].base) or is_reserved(tones[id].edge)):
			found.append("%s wears the colour of a warning" % id)
	for id in WARNINGS + [&"plain", WOUND] as Array[StringName]:
		if not tones.has(id):
			found.append("%s is missing" % id)
	return found
