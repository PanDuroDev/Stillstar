class_name HudWeapons
extends HudPart
## The weapon in hand, left of the skills: its outline and the rounds in it, with no plate.
## The button for reloading comes only when the magazine runs low.

const EXTENT := Vector2(300.0, HudSkills.EXTENT.y)
const LENGTH := 150.0
const HIGH := 46.0
const LETTERS := 46
const LOW_SHARE := 0.25

var _shot: float = 0.0
var _last_rounds: int = 0


func _init() -> void:
	super()
	pin(Vector2.ONE, Vector2(-EXTENT.x - 40.0 - HudSkills.EXTENT.x - 12.0, -EXTENT.y - 26.0), EXTENT)


func update(delta: float, wanted: float) -> void:
	var rounds := combat.gunplay.rounds() if combat.weapon != null and combat.weapon.is_gun() else 0
	if rounds < _last_rounds:
		_shot = 1.0
	_last_rounds = rounds
	_shot = move_toward(_shot, 0.0, delta * 9.0)
	refresh(delta, wanted, [combat.weapon, rounds, _shot, roundi(combat.gunplay.reload_share() * 60.0), InputGlyph.is_gamepad])


func _draw() -> void:
	var data := combat.weapon
	if data == null:
		return
	var foot := HudSkills.GREAT.y
	var right := EXTENT.x
	if data.is_gun():
		right -= _draw_rounds(data, right, foot) + 18.0
	var length := WeaponShapes.length_within(data.id, LENGTH * WeaponShapes.size_of(data.id), HIGH)
	var middle := Vector2(right - length * 0.5, foot - HIGH * 0.5)
	WeaponShapes.draw(self, data.id, middle, length, UiStyle.PAPER, UiStyle.LIME, 4.0)
	_draw_hint(&"next_weapon", middle.x)


func _draw_hint(action: StringName, middle: float) -> void:
	var wide := InputGlyph.draw(null, Vector2.ZERO, action, HudSkills.HINT)
	InputGlyph.draw(self, Vector2(middle - wide * 0.5, HudSkills.GREAT.y + HudSkills.HINT_GAP), action, HudSkills.HINT)


## Returns the width that the number takes. It keeps the room of a full magazine, so the
## weapon does not move while the rounds go down.
func _draw_rounds(data: WeaponData, right: float, foot: float) -> float:
	var left := combat.gunplay.rounds()
	var is_low := left <= data.magazine_size * LOW_SHARE
	var is_reloading := combat.gunplay.is_reloading()
	var tone := UiStyle.GRAY if is_reloading else UiStyle.RED if is_low else UiStyle.PAPER
	var full := "/%d" % data.magazine_size
	var tail := UiStyle.text_width(full, 20)
	var wide := UiStyle.text_width(str(data.magazine_size), LETTERS)
	UiStyle.write(self, Vector2(right - tail, foot - 6.0), full, 20, UiStyle.PAPER, 7)
	var letters := LETTERS + roundi(_shot * 5.0)
	var count := str(left)
	UiStyle.write(self, Vector2(right - tail - 4.0 - UiStyle.text_width(count, letters), foot - 6.0), count, letters, tone, 10)
	var total := wide + tail + 4.0
	if is_reloading:
		var bar := Rect2(right - total, foot + 2.0, total, 5.0)
		UiStyle.meter(self, bar, 1.0, UiStyle.SHADE)
		UiStyle.fill(self, bar, combat.gunplay.reload_share(), UiStyle.LIME)
	elif is_low:
		_draw_hint(&"reload", right - total * 0.5)
	return total
