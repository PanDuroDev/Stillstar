class_name HudQuestGuide
extends HudGuide
## A sign in the world for the story: where the followed task goes on, or, with `is_nearby`,
## a talk that waits close to the player.

## A task or a talk that waits calls from this far.
const CALL := 90.0

var is_nearby: bool = false

var _story: StoryDirector
var _sign := MapMark.new(&"quest", "", Vector3.ZERO)


func _init() -> void:
	super()
	tone = UiStyle.GOLD
	near = 7.0


func _find_goal() -> MapMark:
	if _story == null:
		_story = StoryDirector.of(self)
	if _story == null:
		return null
	var point := _story.nearest_talk(CALL) if is_nearby else _story.goal_of(_story.record.followed)
	if not point.is_finite():
		return null
	_sign.point = point
	return _sign
