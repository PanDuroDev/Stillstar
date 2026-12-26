class_name HudWeapons
extends HudPart
## The weapon in hand on a tile left of the skills, with the rounds in it. The button below
## draws the next weapon, or reloads when the magazine runs low.

const EXTENT := Vector2(240.0, HudSkills.EXTENT.y)
const LENGTH := 128.0
const HIGH := 40.0
const LOW_SHARE := 0.25
## The tile leans into the skills beside it, so its corner reaches over the edge of the part.
const REACH := HudSkills.TILE.x - HudSkills.PITCH

var _shot: float = 0.0
var _last_rounds: int = 0


func _init() -> void:
	super()
	pin(Vector2.ONE, Vector2(-EXTENT.x - HudSkills.EXTENT.x, -EXTENT.y) - Vector2.ONE * UiStyle.MARGIN, EXTENT)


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
	var lean := HudSkills.TILE.y * UiStyle.SLANT
	var length := WeaponShapes.length_within(data.id, LENGTH * WeaponShapes.size_of(data.id), HIGH)
	var full := "/%d" % data.magazine_size
	var rounds := 0.0
	if data.is_gun():
		# The room of a full magazine, so that the weapon does not move while the rounds go down.
		rounds = UiStyle.text_width(str(data.magazine_size), UiStyle.TITLE, UiStyle.heavy()) + UiStyle.text_width(full, UiStyle.SMALL) + UiStyle.UNIT * 2.0
	var wide := minf(LENGTH + rounds + lean * 2.0 + UiStyle.UNIT * 2.0, EXTENT.x + REACH)
	var tile := Rect2(EXTENT.x + REACH - wide, 0.0, wide, HudSkills.TILE.y)
	UiStyle.slab(self, tile, UiStyle.SHADE)
	var middle := Vector2(tile.position.x + lean + UiStyle.UNIT + LENGTH * 0.5, tile.get_center().y)
	WeaponShapes.draw(self, data.id, middle, length, UiStyle.PAPER, UiStyle.LIME)
	var is_low := data.is_gun() and combat.gunplay.rounds() <= data.magazine_size * LOW_SHARE and not combat.gunplay.is_reloading()
	HudSkills.hint(self, &"reload" if is_low else &"next_weapon", tile)
	if data.is_gun():
		_draw_rounds(tile, tile.end.x - lean - UiStyle.UNIT, full, is_low)


func _draw_rounds(tile: Rect2, right: float, full: String, is_low: bool) -> void:
	var is_reloading := combat.gunplay.is_reloading()
	var tone := UiStyle.GRAY if is_reloading else UiStyle.RED if is_low else UiStyle.LIME.lerp(UiStyle.PAPER, 1.0 - _shot)
	var tail := UiStyle.text_width(full, UiStyle.SMALL)
	var count := str(combat.gunplay.rounds())
	var line := UiStyle.baseline(tile.position.y, tile.size.y, UiStyle.TITLE)
	UiStyle.write(self, Vector2(right - tail, line), full, UiStyle.SMALL, UiStyle.PAPER)
	UiStyle.write(self, Vector2(right - tail - 4.0 - UiStyle.text_width(count, UiStyle.TITLE, UiStyle.heavy()), line), count, UiStyle.TITLE, tone, 0, UiStyle.heavy())
	if is_reloading:
		var bar := Rect2(tile.position.x, tile.end.y - 4.0, tile.size.x - (tile.size.y - 4.0) * UiStyle.SLANT, 4.0)
		UiStyle.fill(self, bar, combat.gunplay.reload_share(), UiStyle.LIME)
