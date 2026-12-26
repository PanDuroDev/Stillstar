class_name HudWeapons
extends HudPart
## The weapon in hand on a tile left of the skills, with the rounds in it. The bar above the
## whole corner is its charge for the ultimate. The button below draws the next weapon, or
## reloads when the magazine runs low.

const CHARGE := 6.0
const STRIP := CHARGE + 6.0
const EXTENT := Vector2(208.0, STRIP + HudSkills.EXTENT.y)
const LENGTH := 104.0
const HIGH := 32.0
const LOW_SHARE := 0.25
## The tile leans into the skills beside it, so its corner reaches over the edge of the part.
const REACH := HudSkills.TILE.x - HudSkills.PITCH

var _shot: float = 0.0
var _last_rounds: int = 0


func _init() -> void:
	super()
	pin(Vector2.ONE, Vector2(-EXTENT.x - HudSkills.EXTENT.x, -EXTENT.y) - Vector2.ONE * UiStyle.MARGIN, EXTENT)


func update(delta: float) -> void:
	var rounds := combat.gunplay.rounds() if combat.weapon != null and combat.weapon.is_gun() else 0
	if rounds < _last_rounds:
		_shot = 1.0
	_last_rounds = rounds
	_shot = move_toward(_shot, 0.0, delta * 9.0)
	show_facts([combat.weapon, rounds, roundi(combat.energy), _shot, roundi(combat.gunplay.reload_share() * 60.0), InputGlyph.is_gamepad])


func is_running_low() -> bool:
	var data := combat.weapon
	return data != null and data.is_gun() and combat.gunplay.rounds() <= data.magazine_size * LOW_SHARE


func _draw() -> void:
	var data := combat.weapon
	if data == null:
		return
	var lean := HudSkills.TILE.y * UiStyle.SLANT
	var length := WeaponShapes.length_within(data.id, LENGTH * WeaponShapes.size_of(data.id), HIGH)
	var full := "/%d" % data.magazine_size
	var rounds := 0.0
	if data.is_gun():
		# The room of a full magazine, so that the weapon does not move while the rounds go down.
		rounds = UiStyle.text_width(str(data.magazine_size), UiStyle.LEAD, UiStyle.heavy()) + UiStyle.text_width(full, UiStyle.SMALL) + UiStyle.UNIT * 2.0
	var wide := minf(LENGTH + rounds + lean * 2.0 + UiStyle.UNIT * 2.0, EXTENT.x + REACH)
	var tile := Rect2(EXTENT.x + REACH - wide, STRIP, wide, HudSkills.TILE.y)
	var charge := combat.energy / PlayerCombat.MAXIMUM_ENERGY
	var bar := Rect2(tile.position.x + (tile.size.y + STRIP - CHARGE) * UiStyle.SLANT, 0.0, 0.0, CHARGE)
	bar.size.x = EXTENT.x + HudSkills.EXTENT.x - bar.position.x
	UiStyle.meter(self, bar, 1.0, Color(UiStyle.INK, 0.9), 2.0)
	UiStyle.fill(self, bar, charge, UiStyle.LIME if charge >= 1.0 else UiStyle.VIOLET_LIGHT)
	UiStyle.slab(self, tile, UiStyle.SHADE)
	var middle := Vector2(tile.position.x + lean + UiStyle.UNIT + LENGTH * 0.5, tile.get_center().y)
	WeaponShapes.draw(self, data.id, middle, length, UiStyle.PAPER, UiStyle.LIME)
	var is_low := is_running_low() and not combat.gunplay.is_reloading()
	HudSkills.hint(self, &"reload" if is_low else &"next_weapon", tile)
	if data.is_gun():
		_draw_rounds(tile, tile.end.x - lean - UiStyle.UNIT, full, is_low)


func _draw_rounds(tile: Rect2, right: float, full: String, is_low: bool) -> void:
	var is_reloading := combat.gunplay.is_reloading()
	var tone := UiStyle.GRAY if is_reloading else UiStyle.RED if is_low else UiStyle.LIME.lerp(UiStyle.PAPER, 1.0 - _shot)
	var tail := UiStyle.text_width(full, UiStyle.SMALL)
	var count := str(combat.gunplay.rounds())
	var line := UiStyle.baseline(tile.position.y, tile.size.y, UiStyle.LEAD)
	UiStyle.write(self, Vector2(right - tail, line), full, UiStyle.SMALL, UiStyle.PAPER)
	UiStyle.write(self, Vector2(right - tail - 4.0 - UiStyle.text_width(count, UiStyle.LEAD, UiStyle.heavy()), line), count, UiStyle.LEAD, tone, 0, UiStyle.heavy())
	if is_reloading:
		var bar := Rect2(tile.position.x, tile.end.y - 4.0, tile.size.x - (tile.size.y - 4.0) * UiStyle.SLANT, 4.0)
		UiStyle.fill(self, bar, combat.gunplay.reload_share(), UiStyle.LIME)
