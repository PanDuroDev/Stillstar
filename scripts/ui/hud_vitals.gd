class_name HudVitals
extends HudPart
## Health in the lower left corner, below the characters. The number comes only when health
## is not full, which is when it matters.

const EXTENT := Vector2(312.0, 28.0)
const BAR := Rect2(0.0, 16.0, 240.0, 12.0)
## From here on health is low. The effects of the whole picture read it too.
const LOW := 0.3

## What the last blow took stays pale for a moment, then runs out.
var _late_health: float = 1.0
var _late_wait: float = 0.0
var _struck: float = 0.0


func _init() -> void:
	super()
	pin(Vector2(0.0, 1.0), Vector2(UiStyle.MARGIN, -EXTENT.y - UiStyle.MARGIN), EXTENT)


func strike() -> void:
	_struck = 1.0
	_late_wait = 0.45


## Another character has another health; nothing was lost.
func settle() -> void:
	_late_health = combat.damageable.health / combat.damageable.maximum_health


func update(delta: float) -> void:
	var share := combat.damageable.health / combat.damageable.maximum_health
	_late_wait = maxf(_late_wait - delta, 0.0)
	if share > _late_health:
		_late_health = share
	elif _late_wait <= 0.0:
		_late_health = move_toward(_late_health, share, delta * 0.8)
	_struck = move_toward(_struck, 0.0, delta * 5.0)
	var beat := roundi(_beat() * 12.0) if share < LOW else -1
	show_facts([roundi(share * 400.0), roundi(_late_health * 400.0), _struck, beat])


## A slow pulse while health is low, 0 to 1.
static func _beat() -> float:
	return 0.5 + 0.5 * cos(Time.get_ticks_msec() * 0.001 * TAU * 1.1)


func _draw() -> void:
	var life := combat.damageable
	var share := life.health / life.maximum_health
	var is_low := share < LOW
	var tone := UiStyle.RED.lerp(UiStyle.PAPER, _beat() * 0.15) if is_low else UiStyle.PAPER
	draw_set_transform(Vector2(sin(_struck * 22.0) * 5.0 * _struck, 0.0))
	UiStyle.meter(self, BAR, 1.0, Color(UiStyle.INK, 0.9), 4.0)
	# Dark when little is left, or the bar would look full just after a great blow.
	UiStyle.fill(self, BAR, _late_health, UiStyle.GRAY.darkened(0.45) if is_low else UiStyle.RED.lerp(UiStyle.PAPER, 0.3))
	UiStyle.fill(self, BAR, share, tone.lerp(Color.WHITE, _struck * (0.3 if is_low else 1.0)))
	if share < 1.0:
		UiStyle.write(self, Vector2(BAR.end.x + 12.0, EXTENT.y), str(ceili(life.health)), UiStyle.LEAD, tone, UiStyle.RIM, UiStyle.heavy())
	draw_set_transform(Vector2.ZERO)
