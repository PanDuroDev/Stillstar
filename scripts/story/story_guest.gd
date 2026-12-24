class_name StoryGuest
extends RefCounted
## Somebody of the story who stands at a place and waits to be spoken to. The body is the bare
## character, which is what a DialogueStage wants from a guest. It is there only while the
## player is near, and leaves when nobody looks.

const COME := 90.0
const LEAVE := 120.0
## From here on she turns to whoever comes.
const NOTICE := 14.0
const TURN_SPEED := 4.0
const HEIGHT := 1.8

var person: StringName
var place: Vector3
var body: Node3D
## Nobody needs her any more.
var is_over: bool = false

var _home: Node
var _path: String


func _init(who: StringName, where: Vector3, home: Node) -> void:
	person = who
	place = where
	_home = home
	_path = (load(str(DialogueBook.shared().speakers[who]["enemy"])) as EnemyData).model_path


## True once she is gone for good.
func update(delta: float, player: Node3D, enemies: EnemyDirector) -> bool:
	var gap := place.distance_to(player.global_position)
	if body == null:
		if not is_over and gap < COME:
			_come()
		return is_over
	if (is_over or gap > LEAVE) and not enemies.is_in_view(body.global_position, HEIGHT, COME):
		body.queue_free()
		body = null
		return is_over
	if gap < NOTICE:
		var way := player.global_position - body.global_position
		body.rotation.y = lerp_angle(body.rotation.y, atan2(way.x, way.z), 1.0 - exp(-TURN_SPEED * delta))
	return false


func _come() -> void:
	if ResourceLoader.load_threaded_get_status(_path) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		ResourceLoader.load_threaded_request(_path)
		return
	if ResourceLoader.load_threaded_get_status(_path) != ResourceLoader.THREAD_LOAD_LOADED:
		return
	body = (ResourceLoader.load_threaded_get(_path) as PackedScene).instantiate() as Node3D
	body.name = String(person).capitalize()
	_home.add_child(body)
	body.global_position = place
	(body.get_node(^"AnimationPlayer") as AnimationPlayer).play(DialogueActor.IDLE)
