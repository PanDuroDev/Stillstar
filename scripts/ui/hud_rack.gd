class_name HudRack
extends HudPart
## All weapons in the order of their keys, above the one in hand. The rack comes while
## the player chooses, or stands unarmed near an enemy, and leaves again by itself.

const SLOT := Vector2(78.0, 34.0)
const GAP := 5.0
const PITCH := SLOT.x - SLOT.y * UiStyle.SLANT + GAP
const HIGH := SLOT.y + 24.0
## The longest weapon, clear of both leaning sides.
const LENGTH := 54.0
const SPEED := 9.0

var _lit := PackedFloat32Array()
var _title: String = ""


## As wide as the weapons need.
func _fit() -> void:
	var wide := PITCH * (combat.weapons.size() - 1) + SLOT.x
	pin(Vector2.ONE, Vector2(-wide - 40.0, -HIGH - 26.0 - HudSkills.EXTENT.y - 14.0), Vector2(wide, HIGH))


func update(delta: float, wanted: float) -> void:
	if _lit.size() != combat.weapons.size():
		_lit.resize(combat.weapons.size())
		_fit()
	for index in range(_lit.size()):
		_lit[index] = move_toward(_lit[index], 1.0 if combat.weapons[index] == combat.weapon else 0.0, delta * SPEED)
	if combat.weapon != null:
		_title = combat.weapon.display_name.to_upper()
	refresh(delta, wanted, [combat.weapon, combat.weapons, _lit.duplicate(), InputGlyph.is_gamepad])


func _draw() -> void:
	if combat.weapon != null:
		UiStyle.write(self, Vector2(size.x - 8.0 - UiStyle.text_width(_title, 17), 16.0), _title, 17, UiStyle.PAPER, 6)
	for index in range(combat.weapons.size()):
		_draw_slot(index, Rect2(Vector2(index * PITCH, HIGH - SLOT.y), SLOT), smoothstep(0.0, 1.0, _lit[index]))


## The one in hand is a white slab with a dark weapon; the others are dark with a light one.
func _draw_slot(index: int, box: Rect2, lit: float) -> void:
	var data := combat.weapons[index]
	UiStyle.slab(self, box, UiStyle.SHADE.lerp(UiStyle.PAPER, lit))
	var drop := 0.0 if InputGlyph.is_gamepad else 3.0
	var length := WeaponShapes.length_within(data.id, LENGTH * WeaponShapes.size_of(data.id), box.size.y - 14.0)
	WeaponShapes.draw(self, data.id, box.get_center() + Vector2(0.0, drop), length, UiStyle.PAPER.lerp(UiStyle.INK, lit), UiStyle.LIME.lerp(UiStyle.PAPER, lit))
	if not InputGlyph.is_gamepad:
		UiStyle.write(self, box.position + Vector2(box.size.y * UiStyle.SLANT + 2.0, 12.0), str(index + 1), 12, UiStyle.PAPER.lerp(UiStyle.INK, lit))
