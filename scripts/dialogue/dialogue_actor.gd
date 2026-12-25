class_name DialogueActor
extends RefCounted
## One person in a conversation: a character's body with its clips, face, and gaze. The body
## may be the player's own, an enemy's, or one that was brought only for the talk. Whatever
## was borrowed goes back exactly as it was.

const CLIPS := "res://assets/animations/talk.res"
const LIBRARY := &"talk"
## Clips that begin like this are stances, which go on; all others are gestures.
const STANCE := "Stand_"
const PLAIN := &"Plain"
const IDLE := &"Idle"
const HEAD := &"J_Bip_C_Head"
const BLEND := 0.35
## From the ground to the eyes of a character of plain size.
const EYES := 1.42
## How strongly each expression shows, at first and after a moment. Open mouths and shut eyes
## pass quickly, or the words would look shouted.
const FACES: Dictionary[StringName, Vector2] = {
	&"Smile": Vector2(1.0, 0.8), &"Angry": Vector2(0.9, 0.75), &"Surprise": Vector2(0.75, 0.2),
	&"Sad": Vector2(0.9, 0.75), &"Joy": Vector2(0.85, 0.25),
}
const FACE_FADES := 1.1
## A talk that says nothing about gestures still has some: one of these with a new speaker.
const USUAL: Array[StringName] = [&"Talk_One", &"Talk_Two"]

var id: StringName
var character: Node3D
var gaze: DialogueGaze

var _clips: AnimationPlayer
var _skeleton: Skeleton3D
var _face: FaceLife
var _stance: StringName = IDLE
var _is_own: bool = false
var _face_now: StringName
var _face_left: float = 0.0
var _usual: int = 0
## How to put everything back, last thing first.
var _debts: Array[Callable] = []


func _init(person: StringName, body: Node3D, is_own: bool) -> void:
	id = person
	character = body
	_is_own = is_own
	_clips = body.get_node(^"AnimationPlayer") as AnimationPlayer
	_skeleton = body.get_node(^"Skeleton3D") as Skeleton3D
	_face = body.get_node_or_null(^"FaceLife") as FaceLife
	if not is_own:
		_borrow()
	if not _clips.has_animation_library(LIBRARY):
		_clips.add_animation_library(LIBRARY, load(CLIPS) as AnimationLibrary)
	gaze = DialogueGaze.new()
	_skeleton.add_child(gaze)
	# The hair must hang from the turned head, so its springs run later.
	var springs := _skeleton.get_node_or_null(^"SpringBones")
	_skeleton.move_child(gaze, springs.get_index() if springs != null else 0)
	_clips.animation_finished.connect(_on_finished)
	_clips.speed_scale = 1.0
	_clips.play(IDLE, 0.0)
	_clips.seek(randf() * _clips.current_animation_length, true)


func _borrow() -> void:
	var clip := _clips.current_animation
	var time := _clips.current_animation_position if not clip.is_empty() else 0.0
	var speed := _clips.speed_scale
	var had_clips := _clips.has_animation_library(LIBRARY)
	var driven := _clips.callback_mode_process
	_debts.append(func() -> void:
		_clips.callback_mode_process = driven
		if not clip.is_empty():
			_clips.play(clip, 0.0)
			_clips.seek(time, true)
		_clips.speed_scale = speed
		if not had_clips:
			_clips.remove_animation_library(LIBRARY)
	)
	_clips.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	_keep(character, &"process_mode", Node.PROCESS_MODE_ALWAYS)
	for part in _skeleton.get_children():
		# The game's own aim and look belong to its own view, and hands are free while talking.
		if part is PoseOverlay or part is LookPose or part is TurnSteps:
			_keep(part, &"active", false)
		elif part is BodyMotion:
			# The feet still stand on their own ground.
			_keep(part, &"velocity", Vector3.ZERO)
			_keep(part, &"is_walking", false)
			_keep(part, &"may_touch_walls", false)
		elif part is BoneAttachment3D:
			_keep(part, &"visible", false)


func _keep(node: Node, property: StringName, wanted: Variant) -> void:
	var was: Variant = node.get(property)
	_debts.append(func() -> void:
		if is_instance_valid(node):
			node.set(property, was)
	)
	node.set(property, wanted)


## Gives the body back, or lets go of one that was brought for the talk.
func leave() -> void:
	if is_instance_valid(gaze):
		gaze.free()
	if not is_instance_valid(character):
		return
	if _is_own:
		character.free()
		return
	_clips.animation_finished.disconnect(_on_finished)
	if _face != null:
		_face.speak("")
		_face.show_expression(&"")
	for index in range(_debts.size() - 1, -1, -1):
		_debts[index].call()
	_debts.clear()


func is_here() -> bool:
	return is_instance_valid(character) and character.is_inside_tree()


func turn_to(point: Vector3) -> void:
	var way := point - character.global_position
	character.global_rotation = Vector3(0.0, atan2(way.x, way.z), 0.0)


## The eyes, for cameras and for whoever looks at this person.
func eyes() -> Vector3:
	return character.global_position + Vector3.UP * EYES * character.global_basis.get_scale().y


## Where the face points now, in the world.
func face_way() -> Vector3:
	return (_skeleton.global_basis * gaze.ahead()).normalized()


func has_face() -> bool:
	return _face != null


# --- Acting ---------------------------------------------------------------------


func say(step: DialogueStep, words: String) -> void:
	show_face(step.face)
	if _face != null:
		_face.speak(words)
	if not step.stand.is_empty():
		stand(step.stand)
	if not step.clip.is_empty():
		perform(step.clip)
	elif _stance == IDLE and words.length() > 24:
		perform(USUAL[_usual])
		_usual = (_usual + 1) % USUAL.size()


func hush() -> void:
	if _face != null:
		_face.speak("")


func show_face(face: StringName) -> void:
	_face_now = face
	_face_left = FACE_FADES
	if _face != null:
		_face.show_expression(face, FACES.get(face, Vector2.ZERO).x)


func perform(clip: StringName) -> void:
	_clips.play(String(LIBRARY) + "/" + clip, BLEND)


func stand(stance: StringName) -> void:
	_stance = IDLE if stance == PLAIN else StringName(String(LIBRARY) + "/" + stance)
	_clips.play(_stance, BLEND)


func _on_finished(_clip: StringName) -> void:
	_clips.play(_stance, BLEND)


func advance(delta: float) -> void:
	if _face_left <= 0.0 or _face == null:
		return
	_face_left -= delta
	if _face_left <= 0.0 and FACES.has(_face_now):
		_face.show_expression(_face_now, FACES[_face_now].y)
