class_name DialogueRun
extends RefCounted
## Walks through one talk, step by step. It knows nothing of pictures, sound, or buttons, so a
## test can walk every way through every talk.

## More jumps than this without a line are a circle in the file.
const MOST_JUMPS := 64

var talk: DialogueTalk
var facts: Dictionary
## The step that waits for the player now; null before the first and after the last.
var now: DialogueStep
var is_over: bool = false

var _part: StringName = DialogueTalk.START
var _place: int = 0


func _init(wanted: DialogueTalk, known: Dictionary) -> void:
	talk = wanted
	facts = known


## The next line, choice, or event; null when the talk is over. A choice waits for `choose`.
func advance() -> DialogueStep:
	if now != null and now.kind == DialogueStep.Kind.CHOICE and not is_over:
		return now
	now = null
	for _jump in range(MOST_JUMPS):
		var steps: Array = talk.parts.get(_part, [])
		if is_over or _place >= steps.size():
			break
		var step: DialogueStep = steps[_place]
		_place += 1
		if not DialogueFacts.fits(step.when, facts):
			continue
		match step.kind:
			DialogueStep.Kind.GO:
				_enter(step.to)
			DialogueStep.Kind.END:
				break
			DialogueStep.Kind.CHOICE:
				if not answers(step).is_empty():
					now = step
					return now
			_:
				now = step
				return now
	is_over = true
	return null


## The answers that may be given now.
func answers(step: DialogueStep = now) -> Array[DialogueStep]:
	if step == null:
		return []
	return step.options.filter(func(option: DialogueStep) -> bool: return DialogueFacts.fits(option.when, facts))


## Takes an answer of the choice that waits, and goes to its part.
func choose(answer: DialogueStep) -> void:
	if now == null or not answer in answers():
		return
	now = null
	_enter(answer.to)


func stop() -> void:
	is_over = true
	now = null


func _enter(part: StringName) -> void:
	_part = part
	_place = 0
