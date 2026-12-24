class_name FaceLife
extends Node
## Lets a character of the cast blink now and then, and shows an expression on request.

const CLOSE_TIME := 0.06
const OPEN_TIME := 0.12
const SHORTEST_WAIT := 1.8
const LONGEST_WAIT := 5.5
const EXPRESSION_TIME := 0.18

@export var mesh_path: NodePath = ^"../Skeleton3D/Face"

var _face: MeshInstance3D
var _blink: int = -1
var _wait: float = 2.0
var _time: float = 0.0
var _wanted: Dictionary[int, float] = {}


func _ready() -> void:
	_face = get_node_or_null(mesh_path) as MeshInstance3D
	if _face != null:
		_blink = _face.find_blend_shape_by_name(&"Blink")
	set_process(_blink >= 0)


## Smile, Angry, or Surprise; an empty name returns to the calm face.
func show_expression(expression: StringName, amount: float = 1.0) -> void:
	for index in _wanted:
		_wanted[index] = 0.0
	var shape := _face.find_blend_shape_by_name(expression) if _face != null else -1
	if shape >= 0:
		_wanted[shape] = clampf(amount, 0.0, 1.0)


func _process(delta: float) -> void:
	_time += delta
	if _time > _wait:
		_time = 0.0
		_wait = randf_range(SHORTEST_WAIT, LONGEST_WAIT)
	var lid := _time / CLOSE_TIME if _time < CLOSE_TIME else 1.0 - (_time - CLOSE_TIME) / OPEN_TIME
	_face.set_blend_shape_value(_blink, smoothstep(0.0, 1.0, clampf(lid, 0.0, 1.0)))
	for index in _wanted:
		var now := _face.get_blend_shape_value(index)
		_face.set_blend_shape_value(index, move_toward(now, _wanted[index], delta / EXPRESSION_TIME))
