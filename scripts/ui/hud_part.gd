class_name HudPart
extends Control
## One piece of the interface in the world. It is drawn again only when what it shows has
## changed, so a quiet interface costs almost nothing. What lasts stands in a HudGroup, which
## fades for it; what comes for a moment fades by itself.

const APPEAR_SPEED := 1.0 / UiStyle.SHORT
const LEAVE_SPEED := 1.0 / (UiStyle.LONG * 1.5)

var combat: PlayerCombat
## How much of the part is there, 0 to 1.
var presence: float = 0.0

var _facts: Array = []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


## Fixes the part to a corner or an edge; `anchor` is in shares of the screen.
func pin(anchor: Vector2, offset: Vector2, extent: Vector2) -> void:
	anchor_left = anchor.x
	anchor_right = anchor.x
	anchor_top = anchor.y
	anchor_bottom = anchor.y
	offset_left = offset.x
	offset_top = offset.y
	offset_right = offset.x + extent.x
	offset_bottom = offset.y + extent.y


## Leaves without a fade.
func hide_now() -> void:
	presence = 0.0
	modulate.a = 0.0
	visible = false


## `facts` is everything the picture depends on.
func refresh(delta: float, wanted: float, facts: Array) -> void:
	var speed := APPEAR_SPEED if wanted > presence else LEAVE_SPEED
	if presence != wanted:
		presence = move_toward(presence, wanted, delta * speed)
		modulate.a = presence
		visible = presence > 0.0
	_renew(facts)


## For a part whose group decides when it is seen.
func show_facts(facts: Array) -> void:
	presence = 1.0
	visible = true
	_renew(facts)


func _renew(facts: Array) -> void:
	if is_visible_in_tree() and facts != _facts:
		_facts = facts
		queue_redraw()
