class_name Damageable
extends Node
## Health and daze of its parent body. A full daze bar leaves the target open for a while,
## and an open target takes more damage.

enum Result { LANDED, BLOCKED, IGNORED }

signal damaged(hit: CombatHit, amount: float)
signal dazed
signal daze_ended
signal died

const DAZED_DAMAGE_MULTIPLIER := 1.5
## The height of the player and of the first machine, on which the points to aim at rest.
const USUAL_HEIGHT := 1.75

@export_range(1.0, 100000.0, 1.0) var maximum_health: float = 100.0
## Zero means it cannot be dazed.
@export_range(0.0, 10000.0, 1.0) var daze_limit: float = 0.0
@export_range(0.5, 20.0, 0.5) var daze_duration: float = 5.0
## Daze lost per second after a moment without hits.
@export var daze_recovery: float = 4.0

var health: float
var daze: float = 0.0
var dazed_left: float = 0.0
## May turn a hit away: receives the CombatHit and returns true to block it.
var guard: Callable
## How much of each CombatHit.Kind gets through, both as damage and as daze.
var kind_scales := PackedFloat32Array([1.0, 1.0, 1.0])
var body_height: float = USUAL_HEIGHT

var _daze_rest: float = 0.0


static func of(body: Object) -> Damageable:
	var node := body as Node
	return node.get_node_or_null(^"Damageable") as Damageable if node != null else null


## The middle of a body, where shots and eyes are aimed.
static func middle_of(body: Node3D) -> Vector3:
	var life := of(body)
	return body.global_position + Vector3.UP * (life.body_height / USUAL_HEIGHT if life != null else 1.0)


func _ready() -> void:
	health = maximum_health


func is_alive() -> bool:
	return health > 0.0


func is_dazed() -> bool:
	return dazed_left > 0.0


func take(hit: CombatHit) -> Result:
	if not is_alive():
		return Result.IGNORED
	if guard.is_valid() and guard.call(hit):
		return Result.BLOCKED
	var amount := hit.damage * kind_scales[hit.kind] * (DAZED_DAMAGE_MULTIPLIER if is_dazed() else 1.0)
	health = maxf(health - amount, 0.0)
	damaged.emit(hit, amount)
	if not is_alive():
		daze = 0.0
		dazed_left = 0.0
		died.emit()
	else:
		add_daze(hit.daze * kind_scales[hit.kind])
	return Result.LANDED


func add_daze(amount: float) -> void:
	if daze_limit <= 0.0 or is_dazed() or amount <= 0.0:
		return
	_daze_rest = 2.0
	daze = minf(daze + amount, daze_limit)
	if daze >= daze_limit:
		dazed_left = daze_duration
		dazed.emit()


func heal(amount: float) -> void:
	if is_alive():
		health = minf(health + maxf(amount, 0.0), maximum_health)


func restore() -> void:
	health = maximum_health
	daze = 0.0
	dazed_left = 0.0
	_daze_rest = 0.0


func advance(delta: float) -> void:
	if is_dazed():
		dazed_left = maxf(dazed_left - delta, 0.0)
		daze = daze_limit * dazed_left / daze_duration
		if not is_dazed():
			daze = 0.0
			daze_ended.emit()
		return
	_daze_rest = maxf(_daze_rest - delta, 0.0)
	if _daze_rest <= 0.0:
		daze = maxf(daze - daze_recovery * delta, 0.0)


func _physics_process(delta: float) -> void:
	advance(delta)
