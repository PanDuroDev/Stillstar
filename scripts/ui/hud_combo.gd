class_name HudCombo
extends HudPart
## Hits in a row and the damage they did, in the upper right corner or below a leader's life.

const EXTENT := Vector2(224.0, 88.0)
const LASTS := 2.6
const FEWEST := 2

var hits: int = 0
var damage: float = 0.0

var _left: float = 0.0
var _punch: float = 0.0


func _init() -> void:
	super()
	_place(false)


func _place(is_below_leader: bool) -> void:
	var down := HudLeader.EXTENT.y + UiStyle.UNIT if is_below_leader else 0.0
	pin(Vector2(1.0, 0.0), Vector2(-EXTENT.x - UiStyle.MARGIN - HudGroup.inset_of(get_parent_area_size()), UiStyle.MARGIN + down), EXTENT)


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


func update(delta: float, is_below_leader: bool) -> void:
	_place(is_below_leader)
	_left = maxf(_left - delta, 0.0)
	_punch = move_toward(_punch, 0.0, delta * 7.0)
	var is_shown := _left > 0.0 and hits >= FEWEST
	refresh(delta, 1.0 if is_shown else 0.0, [hits, _punch, roundi(_left * 60.0)])


func _draw() -> void:
	var right := EXTENT.x
	var label := UiStyle.text_width("HITS", UiStyle.TEXT)
	UiStyle.write(self, Vector2(right - label, 36.0), "HITS", UiStyle.TEXT, UiStyle.PAPER, UiStyle.RIM)
	var count := str(hits)
	var wide := UiStyle.text_width(count, UiStyle.TITLE, UiStyle.heavy())
	# A blow makes the number jump; it grows from its foot, beside the word.
	draw_set_transform(Vector2(right - label - UiStyle.UNIT, 36.0), 0.0, Vector2.ONE * (1.0 + _punch * 0.3))
	UiStyle.write(self, Vector2(-wide, 0.0), count, UiStyle.TITLE, UiStyle.LIME.lerp(Color.WHITE, _punch), UiStyle.RIM + 2, UiStyle.heavy())
	draw_set_transform(Vector2.ZERO)
	var line := Rect2(right - 112.0, 48.0, 112.0, 4.0)
	UiStyle.meter(self, line, 1.0, UiStyle.SHADE)
	UiStyle.fill(self, line, _left / LASTS, UiStyle.LIME)
	var total := "%d DAMAGE" % roundi(damage)
	UiStyle.write(self, Vector2(right - UiStyle.text_width(total, UiStyle.SMALL), 76.0), total, UiStyle.SMALL, UiStyle.PAPER, UiStyle.RIM)
