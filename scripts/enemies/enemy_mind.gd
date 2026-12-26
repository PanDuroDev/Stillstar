class_name EnemyMind
extends LimboHSM
## What decides for one enemy: a LimboAI state machine. Blows, staggers, a daze, and death
## have exact times, so each is a plain state that runs in every tick. Between them a
## behaviour tree chooses, ai/trees/calm.tres or ai/trees/fight.tres, a few times a second.

const CALM := preload("res://ai/trees/calm.tres")
const FIGHT := preload("res://ai/trees/fight.tres")
## The body goes on with what was chosen last until the tree is asked again.
const THINK_INTERVAL := 0.1

var _enemy: Enemy
var _calm: BTState
var _fight: BTState
var _moments: Dictionary[Enemy.State, LimboState] = {}
## Where the machine goes once the running update is over.
var _next: LimboState
var _is_updating: bool = false
var _until_thought: float = 0.0
var _gathered: float = 0.0


func _init(enemy: Enemy) -> void:
	_enemy = enemy
	name = "Mind"
	update_mode = LimboHSM.MANUAL


func _ready() -> void:
	_calm = _tree(&"Calm", CALM)
	_fight = _tree(&"Fight", FIGHT)
	var runs: Dictionary[Enemy.State, Callable] = {
		Enemy.State.WARNING: _enemy.warn, Enemy.State.STRIKING: _enemy.strike,
		Enemy.State.RECOVERING: _enemy.recover, Enemy.State.STAGGERED: _enemy.reel,
		Enemy.State.OPEN: Callable(), Enemy.State.DEAD: _enemy.lie_dead,
	}
	for moment in runs:
		var state := LimboState.new().named(String(Enemy.State.find_key(moment)).capitalize())
		if runs[moment].is_valid():
			state.call_on_update(runs[moment])
		_moments[moment] = state
		add_child(state)
	initialize(_enemy)
	set_active(true)
	_weigh_ways()


func _tree(title: String, tree: BehaviorTree) -> BTState:
	var state := BTState.new()
	state.name = title
	state.behavior_tree = tree
	state.set_scene_root_hint(_enemy)
	add_child(state)
	return state


## The ways to wait are the children of the last branch, named after the fields of the manner.
func _weigh_ways() -> void:
	var root_task := _fight.get_bt_instance().get_root_task()
	var ways := root_task.get_child(root_task.get_child_count() - 1) as BTProbabilitySelector
	for index in range(ways.get_child_count()):
		ways.set_weight(index, _enemy.data.manner.get(ways.get_child(index).custom_name))


## Brings the machine to where a state of the body belongs.
func follow(state: Enemy.State, is_afresh: bool = false) -> void:
	var place: LimboState = _moments.get(state, _fight if state > Enemy.State.DEAD else _calm)
	if _is_updating:
		_next = place
	elif is_afresh or get_active_state() != place:
		_move_to(place)


func _move_to(place: LimboState) -> void:
	_next = null
	if not is_active():
		set_active(true)
	change_active_state(place)
	think_soon()


## Something happened that cannot wait for the next thought.
func think_soon() -> void:
	_until_thought = 0.0


func think(delta: float) -> void:
	_gathered += delta
	_until_thought -= delta
	if _until_thought > 0.0 and not _moments.has(_enemy.state):
		return
	_until_thought = THINK_INTERVAL
	_is_updating = true
	update(_gathered)
	_is_updating = false
	_gathered = 0.0
	if _next != null:
		if _next != get_active_state():
			_move_to(_next)
		_next = null
