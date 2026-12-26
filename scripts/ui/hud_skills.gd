class_name HudSkills
extends HudPart
## The two skills that have to be waited for, in the lower right corner: the ultimate and
## the dodge. Attacks are always there, so they need no picture; HudHints teaches them.

## Every tile of this corner, the weapon's too, is as high as this, with its button below.
const TILE := Vector2(72.0, 60.0)
const HINT_GAP := 8.0
## From one tile to the next: they lean into each other with one unit between them.
const PITCH := TILE.x - TILE.y * UiStyle.SLANT + UiStyle.UNIT
const EXTENT := Vector2(PITCH + TILE.x, TILE.y + HINT_GAP + UiStyle.KEY)


func _init() -> void:
	super()
	pin(Vector2.ONE, Vector2(-EXTENT.x, -EXTENT.y) - Vector2.ONE * UiStyle.MARGIN, EXTENT)


func update(delta: float, wanted: float) -> void:
	var pulse := roundi(fposmod(Time.get_ticks_msec() * 0.001, 1.2) * 20.0) if is_ultimate_ready() else -1
	refresh(delta, wanted, [
		roundi(combat.energy), combat.dodges_left(), roundi(combat.dodge_rest_share() * 40.0), pulse, InputGlyph.is_gamepad,
	])


func is_ultimate_ready() -> bool:
	return combat.weapon != null and not combat.weapon.is_bare and combat.energy >= PlayerCombat.MAXIMUM_ENERGY


## Both stand on one line, each with its button below.
func _draw() -> void:
	var great := Rect2(Vector2(PITCH, 0.0), TILE)
	_draw_ultimate(great)
	hint(self, &"ultimate", great)
	var helper := Rect2(Vector2.ZERO, TILE)
	_draw_dodge(helper)
	hint(self, &"sprint", helper)


## The button of a tile, below the middle of its foot.
static func hint(canvas: CanvasItem, action: StringName, box: Rect2) -> void:
	var wide := InputGlyph.draw(null, Vector2.ZERO, action)
	var middle := box.get_center().x - box.size.y * UiStyle.SLANT * 0.5
	InputGlyph.draw(canvas, Vector2(middle - wide * 0.5, box.end.y + HINT_GAP), action)


## Dark when it cannot be used, while the rest runs out from the foot of the tile.
func _draw_dodge(box: Rect2) -> void:
	var left := combat.dodges_left()
	UiStyle.slab(self, box, UiStyle.SHADE)
	if left == 0:
		_rise(box, 1.0 - combat.dodge_rest_share(), Color(UiStyle.GRAY, 0.6))
	HudIcon.draw(self, &"dodge", box.get_center() - Vector2(0.0, 3.0), box.size.y * 0.3, Color(UiStyle.PAPER, 1.0 if left > 0 else 0.35))
	var count := PlayerCombat.DODGES_IN_A_ROW
	var wide := (box.size.x - (box.size.y - 4.0) * UiStyle.SLANT - (count - 1) * 3.0) / count
	for index in range(count):
		var charge := Rect2(box.position.x + index * (wide + 3.0), box.end.y - 4.0, wide, 4.0)
		UiStyle.slab(self, charge, UiStyle.PAPER if index < left else Color(UiStyle.PAPER, 0.25))


## Fills a tile from its foot, along the leaning sides.
func _rise(box: Rect2, share: float, color: Color) -> void:
	var high := box.size.y * clampf(share, 0.0, 1.0)
	if high > 1.0:
		UiStyle.slab(self, Rect2(box.position.x, box.end.y - high, box.size.x - (box.size.y - high) * UiStyle.SLANT, high), color)


func _draw_ultimate(box: Rect2) -> void:
	var is_ready := is_ultimate_ready()
	if is_ready:
		var pulse := fposmod(Time.get_ticks_msec() * 0.001, 1.2) / 1.2
		UiStyle.outline(self, box.grow(2.0 + pulse * 6.0), Color(UiStyle.LIME, 1.0 - pulse), 2.5)
	UiStyle.slab(self, box, UiStyle.LIME if is_ready else UiStyle.SHADE)
	if not is_ready:
		_rise(box, combat.energy / PlayerCombat.MAXIMUM_ENERGY, UiStyle.VIOLET)
	HudIcon.draw(self, &"ultimate", box.get_center(), box.size.y * 0.38, UiStyle.INK if is_ready else Color(UiStyle.PAPER, 0.6))
