class_name HudWeapons
extends HudPart
## The weapon in hand on a card at the right, with its rounds as the largest number of the
## screen, and above it the four weapons in the order of their keys.

const EXTENT := Vector2(430.0, 164.0)
const CARD := Rect2(0.0, 60.0, 430.0, 104.0)
## A blade has no rounds, so its card is shorter.
const MELEE_LEFT := 158.0
const SLOT := Vector2(103.0, 50.0)
const SLOT_GAP := 6.0
const SPEED := 9.0
const LOW_SHARE := 0.25

var _lit := PackedFloat32Array()
## How far the card is out; without a weapon the row of four stands in its place.
var _held: float = 0.0
var _shown: WeaponData
var _shot: float = 0.0
var _last_rounds: int = 0


func _init() -> void:
	super()
	pin(Vector2.ONE, Vector2(-EXTENT.x - 40.0, -EXTENT.y - 28.0 - HudSkills.EXTENT.y - 14.0), EXTENT)


func update(delta: float, wanted: float) -> void:
	_lit.resize(combat.weapons.size())
	for index in range(_lit.size()):
		_lit[index] = move_toward(_lit[index], 1.0 if combat.weapons[index] == combat.weapon else 0.0, delta * SPEED)
	if combat.weapon != null and combat.weapon != _shown:
		_shown = combat.weapon
		_held = 0.0
	_held = move_toward(_held, 1.0 if combat.weapon != null else 0.0, delta * SPEED)
	var rounds := combat.gunplay.rounds() if combat.weapon != null and combat.weapon.is_gun() else 0
	if rounds < _last_rounds:
		_shot = 1.0
	_last_rounds = rounds
	_shot = move_toward(_shot, 0.0, delta * 9.0)
	refresh(delta, wanted, [
		_shown, _held, _lit.duplicate(), rounds, _shot, combat.gunplay.is_reloading(), InputGlyph.is_gamepad
	])


func _draw() -> void:
	var out := smoothstep(0.0, 1.0, _held)
	if _shown != null and out > 0.0:
		_draw_card(out)
	# The row sinks to the corner while the hands are empty.
	var y := (1.0 - out) * (EXTENT.y - SLOT.y + HudSkills.EXTENT.y + 14.0) if combat.weapon == null else 0.0
	var pitch := SLOT.x - SLOT.y * UiStyle.SLANT + SLOT_GAP
	var left := EXTENT.x - pitch * combat.weapons.size() - SLOT.y * UiStyle.SLANT + SLOT_GAP
	for index in range(combat.weapons.size()):
		_draw_slot(index, Rect2(Vector2(left + index * pitch, y), SLOT), smoothstep(0.0, 1.0, _lit[index]))
	if InputGlyph.is_gamepad:
		var wide := InputGlyph.draw(null, Vector2.ZERO, &"next_weapon", HudSkills.HINT)
		InputGlyph.draw(self, Vector2(left - wide - 6.0, y + (SLOT.y - HudSkills.HINT) * 0.5), &"next_weapon", HudSkills.HINT)


## The one in hand is a white slab with a dark weapon; the others are dark with a light one.
func _draw_slot(index: int, box: Rect2, lit: float) -> void:
	var data := combat.weapons[index]
	UiStyle.slab(self, box, UiStyle.SHADE.lerp(UiStyle.PAPER, lit))
	var room := 0.0 if InputGlyph.is_gamepad else 14.0
	var middle := box.get_center() + Vector2(room * 0.5, room * 0.35)
	var length := WeaponShapes.length_within(data.id, box.size.x - 24.0, box.size.y - 20.0 + (14.0 - room))
	WeaponShapes.draw(self, data.id, middle, length, UiStyle.PAPER.lerp(UiStyle.INK, lit), UiStyle.LIME.lerp(UiStyle.INK, lit))
	if not InputGlyph.is_gamepad:
		UiStyle.write(self, box.position + Vector2(box.size.y * UiStyle.SLANT + 5.0, 19.0), str(index + 1), 18, UiStyle.PAPER.lerp(UiStyle.INK, lit))


func _draw_card(out: float) -> void:
	var data := _shown
	var left := CARD.position.x if data.is_gun() else MELEE_LEFT
	var card := Rect2(left + (1.0 - out) * 60.0, CARD.position.y, CARD.end.x - left - (1.0 - out) * 60.0, CARD.size.y)
	UiStyle.slab(self, card, Color(UiStyle.SHADE, UiStyle.SHADE.a * out))
	UiStyle.blade(self, card, true, Color(UiStyle.LIME, out))
	var length := WeaponShapes.length_within(data.id, 226.0, 58.0)
	WeaponShapes.draw(self, data.id, Vector2(CARD.end.x - 144.0, card.position.y + 40.0), length, Color(UiStyle.PAPER, out), Color(UiStyle.LIME, out))
	var title := data.display_name.to_upper()
	UiStyle.write(self, Vector2(CARD.end.x - 48.0 - UiStyle.text_width(title, 21), card.end.y - 11.0), title, 21, Color(UiStyle.PAPER, out))
	if data.is_gun() and combat.weapon == data:
		_draw_rounds(data, card, out)


func _draw_rounds(data: WeaponData, card: Rect2, alpha: float) -> void:
	var left := combat.gunplay.rounds()
	var tone := Color(UiStyle.RED if left <= data.magazine_size * LOW_SHARE else UiStyle.PAPER, alpha)
	if combat.gunplay.is_reloading():
		tone = Color(UiStyle.GRAY, alpha)
	var letters := 66 + roundi(_shot * 6.0)
	var count := str(left)
	var at := card.position + Vector2(98.0, 66.0)
	UiStyle.write(self, at - Vector2(UiStyle.text_width(count, letters), 0.0), count, letters, tone)
	UiStyle.write(self, at + Vector2(6.0, 0.0), "/%d" % data.magazine_size, 24, Color(UiStyle.PAPER, 0.75 * alpha))
	# One tick for each round in the magazine.
	var foot := card.position + Vector2(20.0, 80.0)
	var pitch := 128.0 / data.magazine_size
	for index in range(data.magazine_size):
		var tick := Rect2(foot + Vector2(index * pitch, 0.0), Vector2(maxf(pitch - 1.5, 2.0), 11.0))
		draw_rect(tick, tone if index < left else Color(UiStyle.PAPER, 0.2 * alpha))
