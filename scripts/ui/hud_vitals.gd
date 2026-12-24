class_name HudVitals
extends HudPart
## Health and energy in the lower left corner, the counterpart of the weapon card at the
## right. The star before the energy is the star of the ultimate, which is what it pays for.

const EXTENT := Vector2(430.0, 104.0)
const BAR := Rect2(146.0, 20.0, 264.0, 28.0)
const ENERGY := Rect2(152.0, 70.0, 242.0, 12.0)
const COUNT_RIGHT := 130.0
const LETTERS := 50
const LOW := 0.3

## What the last blow took stays pale for a moment, then runs out.
var _late_health: float = 1.0
var _late_wait: float = 0.0
var _struck: float = 0.0


func _init() -> void:
	super()
	pin(Vector2(0.0, 1.0), Vector2(40.0, -EXTENT.y - 28.0), EXTENT)


func strike() -> void:
	_struck = 1.0
	_late_wait = 0.45


func update(delta: float, wanted: float) -> void:
	var share := combat.damageable.health / combat.damageable.maximum_health
	_late_wait = maxf(_late_wait - delta, 0.0)
	if share > _late_health:
		_late_health = share
	elif _late_wait <= 0.0:
		_late_health = move_toward(_late_health, share, delta * 0.8)
	_struck = move_toward(_struck, 0.0, delta * 5.0)
	var beat := roundi(_beat() * 12.0) if share < LOW else -1
	refresh(delta, wanted, [roundi(share * 400.0), roundi(_late_health * 400.0), _struck, roundi(combat.energy), beat])


## A slow pulse while health is low, 0 to 1.
static func _beat() -> float:
	return 0.5 + 0.5 * cos(Time.get_ticks_msec() * 0.001 * TAU * 1.1)


func _draw() -> void:
	var life := combat.damageable
	var share := life.health / life.maximum_health
	var is_low := share < LOW
	var tone := UiStyle.RED if is_low else UiStyle.PAPER
	draw_set_transform(Vector2(sin(_struck * 22.0) * 6.0 * _struck, 0.0))
	var plate := Rect2(0.0, 0.0, EXTENT.x, EXTENT.y)
	UiStyle.slab(self, plate, UiStyle.SHADE.lerp(Color(UiStyle.RED, 0.85), _struck * 0.6))
	var edge := UiStyle.RED.lerp(UiStyle.PAPER, _beat() * 0.5) if is_low else UiStyle.LIME
	UiStyle.blade(self, plate, false, edge)

	var count := str(ceili(life.health))
	UiStyle.write(self, Vector2(COUNT_RIGHT - UiStyle.text_width(count, LETTERS), 54.0), count, LETTERS, tone)
	UiStyle.fill(self, BAR, 1.0, Color(UiStyle.PAPER, 0.16))
	UiStyle.fill(self, BAR, _late_health, UiStyle.RED.lerp(UiStyle.PAPER, 0.3 if not is_low else 0.65))
	UiStyle.fill(self, BAR, share, tone.lerp(Color.WHITE, _struck))
	# Quarters, cut out of the bar, tell how much is left without the number.
	for quarter in range(1, 4):
		var at := BAR.position + Vector2(BAR.size.y * UiStyle.SLANT + (BAR.size.x - BAR.size.y * UiStyle.SLANT) * quarter * 0.25, 0.0)
		UiStyle.stroke(self, at, at + Vector2(-BAR.size.y * UiStyle.SLANT, BAR.size.y), 2.5, UiStyle.INK)

	var energy := combat.energy / PlayerCombat.MAXIMUM_ENERGY
	var glow := UiStyle.LIME if energy >= 1.0 else UiStyle.VIOLET_LIGHT
	HudIcon.draw(self, &"ultimate", Vector2(ENERGY.position.x - 20.0, ENERGY.get_center().y), 13.0, glow if energy > 0.0 else UiStyle.GRAY)
	UiStyle.fill(self, ENERGY, 1.0, Color(UiStyle.PAPER, 0.16))
	UiStyle.fill(self, ENERGY, energy, glow)
	draw_set_transform(Vector2.ZERO)
