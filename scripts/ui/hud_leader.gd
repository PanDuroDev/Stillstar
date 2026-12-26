class_name HudLeader
extends HudPart
## The life of a leader in the upper right corner, with the name above it. It keeps the last
## picture while its group leaves.

const BAR := Vector2(360.0, 10.0)
const EXTENT := Vector2(BAR.x, 64.0)

var _enemy: Enemy
var _title: String = ""
var _share: float = 0.0
var _late: float = 0.0
## The daze from 0 to 1, or less than 0 for somebody who has none.
var _daze: float = -1.0
var _is_dazed: bool = false


func _init() -> void:
	super()
	pin(Vector2(1.0, 0.0), Vector2(-EXTENT.x - UiStyle.MARGIN, UiStyle.MARGIN), EXTENT)


## `late` is the share before the last blow. Without a leader the last one stays as he was.
func update(leader: Enemy, late: float) -> void:
	if leader != null:
		var life := leader.damageable
		_enemy = leader
		_title = leader.data.display_name.to_upper()
		_share = life.health / life.maximum_health
		_late = late
		_daze = life.daze / life.daze_limit if life.daze_limit > 0.0 else -1.0
		_is_dazed = life.is_dazed()
	elif is_instance_valid(_enemy) and not _enemy.damageable.is_alive():
		_share = 0.0
		_late = 0.0
	show_facts([_title, _share, _late, _daze, _is_dazed])


func _draw() -> void:
	var title := _title + ("   DAZED" if _is_dazed else "")
	var wide := UiStyle.text_width(title, UiStyle.LEAD, UiStyle.heavy())
	UiStyle.write(self, Vector2(EXTENT.x - wide, 28.0), title, UiStyle.LEAD, UiStyle.GOLD if _is_dazed else UiStyle.PAPER, UiStyle.RIM, UiStyle.heavy())
	HudTargets.draw_life(self, Rect2(Vector2(0.0, 40.0), BAR), _share, _late, _daze)
