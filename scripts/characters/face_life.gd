class_name FaceLife
extends Node
## Lets a character of the cast blink now and then, shows an expression on request, and moves
## the mouth to words.

const CLOSE_TIME := 0.06
const OPEN_TIME := 0.12
const SHORTEST_WAIT := 1.8
const LONGEST_WAIT := 5.5
const EXPRESSION_TIME := 0.18
## Mouth shapes by letter. People open the mouth less than each vowel alone would ask for.
const VOWELS: Dictionary[String, StringName] = {
	"a": &"MouthA", "e": &"MouthE", "i": &"MouthI", "y": &"MouthI", "o": &"MouthO", "u": &"MouthU", "w": &"MouthU",
}
const CLOSED_LETTERS := "mbpfv"
const QUIET_LETTERS := " .,;:!?-\u2026"
const MOUTHS: Array[StringName] = [&"MouthA", &"MouthI", &"MouthU", &"MouthE", &"MouthO"]
const WIDEST := 0.62
const CONSONANT := 0.18
const MOUTH_PACE := 16.0
## Letters that are spoken in a second.
const SPEECH_PACE := 14.0

@export var mesh_path: NodePath = ^"../Skeleton3D/Face"

var _face: MeshInstance3D
var _blink: int = -1
var _wait: float = 2.0
var _time: float = 0.0
var _wanted: Dictionary[int, float] = {}
var _words: String = ""
var _said: float = 0.0
## Blend shapes of the mouth, in the order of MOUTHS; empty for a face without them.
var _mouths: PackedInt32Array = []
var _is_mouth_open: bool = false


func _ready() -> void:
	_face = get_node_or_null(mesh_path) as MeshInstance3D
	if _face != null:
		_blink = _face.find_blend_shape_by_name(&"Blink")
		for mouth in MOUTHS:
			if _face.find_blend_shape_by_name(mouth) >= 0:
				_mouths.append(_face.find_blend_shape_by_name(mouth))
	set_process(_blink >= 0)


## Smile, Angry, Surprise, Sad, or Joy; an empty name returns to the calm face.
func show_expression(expression: StringName, amount: float = 1.0) -> void:
	for index in _wanted:
		_wanted[index] = 0.0
	var shape := _face.find_blend_shape_by_name(expression) if _face != null else -1
	if shape >= 0:
		_wanted[shape] = clampf(amount, 0.0, 1.0)


## Moves the mouth to some words at the pace of speech; an empty text shuts it.
func speak(words: String) -> void:
	_words = words.to_lower()
	_said = 0.0


func is_speaking() -> bool:
	return _said < _words.length()


## The mouth shape for a letter and how far it opens. Letters without a vowel of their own, and
## other alphabets, borrow one by their number, so that the mouth still moves.
static func mouth_for(letter: String) -> Array:
	if letter in QUIET_LETTERS or letter in CLOSED_LETTERS:
		return [&"", 0.0]
	if VOWELS.has(letter):
		return [VOWELS[letter], WIDEST]
	var code := letter.unicode_at(0)
	return [MOUTHS[code % MOUTHS.size()], CONSONANT if code < 128 else WIDEST * 0.7]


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
	if is_speaking() or _is_mouth_open:
		_move_mouth(delta)


func _move_mouth(delta: float) -> void:
	var shape: Array = mouth_for(_words[int(_said)]) if is_speaking() else [&"", 0.0]
	_said += delta * SPEECH_PACE
	_is_mouth_open = false
	for index in range(_mouths.size()):
		var wanted: float = shape[1] if MOUTHS[index] == shape[0] else 0.0
		var now := lerpf(_face.get_blend_shape_value(_mouths[index]), wanted, 1.0 - exp(-MOUTH_PACE * delta))
		if now < 0.004 and wanted == 0.0:
			now = 0.0
		_is_mouth_open = _is_mouth_open or now > 0.0
		_face.set_blend_shape_value(_mouths[index], now)
