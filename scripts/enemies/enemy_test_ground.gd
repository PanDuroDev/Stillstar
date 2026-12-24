class_name EnemyTestGround
extends Node3D
## A bare place to try enemies: flat ground, a slope, walls, and a pillar. Those of the rows
## only stand there to be looked at and struck. The fights come one after another; the next
## begins a little after the last enemy falls.

const REST := 4.0
const ROW_GAP := 2.4

@export var rows: Array[EnemyData]
@export_range(1, 20) var row_length: int = 10
@export var fights: Array[EnemyCamp]
@export var fight_place := Vector3(0.0, 0.05, -18.0)

var _next: int = 0
var _rest_left: float = REST
var _living: Array[Enemy] = []


func _ready() -> void:
	# After the player, who is a child too.
	_fill_rows.call_deferred()


func _fill_rows() -> void:
	for index in range(rows.size()):
		var place := Vector3((index % row_length - (row_length - 1) * 0.5) * ROW_GAP, 0.05, 14.0 + index / row_length * 3.0)
		var enemy := EnemyDirector.of(self).fetch(rows[index], 1, place, Vector3.FORWARD, self)
		if enemy != null:
			enemy.is_passive = true


func _physics_process(delta: float) -> void:
	if not _living.is_empty() or _next >= fights.size():
		return
	_rest_left -= delta
	if _rest_left <= 0.0:
		_rest_left = REST
		begin(fights[_next])
		_next += 1


func begin(camp: EnemyCamp) -> void:
	var director := EnemyDirector.of(self)
	for group in camp.groups:
		for _index in range(group.count):
			var place := fight_place + director.scatter(camp.radius)
			var enemy := director.fetch(group.data, group.level, place, Vector3.BACK, self)
			if enemy != null:
				_living.append(enemy)
				enemy.gone.connect(_take_away, CONNECT_ONE_SHOT)


func _take_away(enemy: Enemy) -> void:
	_living.erase(enemy)
	EnemyDirector.of(self).give_back(enemy)
