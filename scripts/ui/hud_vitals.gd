class_name HudVitals
extends HudPart
## Health low in the middle, close to the character, where a glance is short; below it the
## energy that pays for the ultimate, with the same star. The number comes only when health is
## not full, which is when it matters.

const SIDE := 56.0
const EXTENT := Vector2(360.0 + SIDE * 2.0, 40.0)
const BAR := Rect2(SIDE, 4.0, 360.0, 16.0)
const ENERGY := Rect2(SIDE, 30.0, 352.0, 6.0)
const LOW := 0.3

## What the last blow took stays pale for a moment, then runs out.
var _late_health: float = 1.0
var _late_wait: float = 0.0
var _struck: float = 0.0


func _init() -> void:
	super()
	pin(Vector2(0.5, 1.0), Vector2(-EXTENT.x * 0.5, -EXTENT.y - UiStyle.MARGIN), EXTENT)


func strike() -> void:
	_struck = 1.0
	_late_wait = 0.45


## Another character has another health; nothing was lost.
func settle() -> void:
	_late_health = combat.damageable.health / combat.damageable.maximum_health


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
	var tone := UiStyle.RED.lerp(UiStyle.PAPER, _beat() * 0.35) if is_low else UiStyle.PAPER
	draw_set_transform(Vector2(sin(_struck * 22.0) * 5.0 * _struck, 0.0))
	UiStyle.meter(self, BAR, 1.0, Color(UiStyle.INK, 0.9), 4.0)
	UiStyle.fill(self, BAR, _late_health, UiStyle.RED.lerp(UiStyle.PAPER, 0.3 if not is_low else 0.65))
	UiStyle.fill(self, BAR, share, tone.lerp(Color.WHITE, _struck))
	if share < 1.0:
		UiStyle.write(self, Vector2(BAR.end.x + 12.0, UiStyle.baseline(BAR.position.y, BAR.size.y, UiStyle.LEAD)), str(ceili(life.health)), UiStyle.LEAD, tone, UiStyle.RIM, UiStyle.heavy())

	var energy := combat.energy / PlayerCombat.MAXIMUM_ENERGY
	var glow := UiStyle.LIME if energy >= 1.0 else UiStyle.VIOLET_LIGHT
	var star := Vector2(ENERGY.position.x - 16.0, ENERGY.get_center().y - 2.0)
	HudIcon.draw(self, &"ultimate", star, 12.0, UiStyle.INK)
	HudIcon.draw(self, &"ultimate", star, 9.0, glow)
	UiStyle.meter(self, ENERGY, 1.0, Color(UiStyle.INK, 0.9), 3.0)
	UiStyle.fill(self, ENERGY, energy, glow)
	draw_set_transform(Vector2.ZERO)
