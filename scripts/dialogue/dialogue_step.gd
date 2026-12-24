class_name DialogueStep
extends RefCounted
## One step of a talk: a line, a choice between answers, a jump, an event, or the end.

enum Kind { LINE, CHOICE, GO, EVENT, END }

var kind := Kind.LINE
## The speaker's id.
var who: StringName
## The id of the text, never the text itself.
var line: StringName
var face: StringName = &"Calm"
## A gesture that is made once, and a stance that is kept from here on.
var clip: StringName
var stand: StringName
var shot: StringName = &"auto"
var look: StringName = &"partner"
## Seconds of silence before the line.
var pause: float = 0.0
## The part that a jump or an answer leads to.
var to: StringName
var event: StringName
var options: Array[DialogueStep] = []
## Conditions, as DialogueFacts reads them. A step whose conditions fail is passed over.
var when: Dictionary = {}
