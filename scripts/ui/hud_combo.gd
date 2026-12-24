class_name HudCombo
extends HudPart
## Hits in a row and the damage they did, at the right edge above the weapons.

const EXTENT := Vector2(260.0, 118.0)
const LASTS := 2.6
const FEWEST := 2

var hits: int = 0
var damage: float = 0.0

var _left: float = 0.0
var _punch: float = 0.0


func _init() -> void:
	super()
	pin(Vector2(1.0, 0.0), Vector2(-EXTENT.x - 40.0, 160.0), EXTENT)


func add(amount: float) -> void:
	if _left <= 0.0:
		hits = 0
		damage = 0.0
	hits += 1
	damage += amount
	_left = LASTS
	_punch = 1.0


func drop() -> void:
	_left = 0.0


func update(delta: float) -> void:
	_left = maxf(_left - delta, 0.0)
	_punch = move_toward(_punch, 0.0, delta * 7.0)
	var is_shown := _left > 0.0 and hits >= FEWEST
	refresh(delta, 1.0 if is_shown else 0.0, [hits, _punch, roundi(_left * 60.0)])


func _draw() -> void:
	var right := EXTENT.x
	var label := UiStyle.text_width("HITS", 26)
	UiStyle.write(self, Vector2(right - label, 62.0), "HITS", 26, UiStyle.PAPER, 9)
	var letters := 70 + roundi(_punch * 16.0)
	var count := str(hits)
	UiStyle.write(self, Vector2(right - label - 10.0 - UiStyle.text_width(count, letters), 62.0), count, letters, UiStyle.LIME.lerp(Color.WHITE, _punch), 16)
	var line := Rect2(right - 150.0, 74.0, 150.0, 5.0)
	UiStyle.meter(self, line, 1.0, UiStyle.SHADE)
	UiStyle.fill(self, line, _left / LASTS, UiStyle.LIME)
	var total := "%d DAMAGE" % roundi(damage)
	UiStyle.write(self, Vector2(right - UiStyle.text_width(total, 20), 104.0), total, 20, UiStyle.PAPER, 8)
