class_name DialogueTalk
extends RefCounted
## One conversation: who takes part, when it fits, and its named parts, each a list of steps.

const START := &"start"

var id: StringName
## The two people. Which of them the player is does not matter unless `when` says so.
var cast: Array[StringName] = []
var when: Dictionary = {}
## A called talk only begins when somebody asks for it by its id.
var is_called: bool = false
var parts: Dictionary[StringName, Array] = {}


func lines() -> Array[DialogueStep]:
	var found: Array[DialogueStep] = []
	for part: Array in parts.values():
		for step: DialogueStep in part:
			if step.kind == DialogueStep.Kind.LINE:
				found.append(step)
			found.append_array(step.options)
	return found
