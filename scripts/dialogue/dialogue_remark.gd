class_name DialogueRemark
extends RefCounted
## One or two short lines that are said while the game goes on.

var id: StringName
## What it answers, one of DialogueRemarks.EVENTS.
var event: StringName
var when: Dictionary = {}
## Lines only: a speaker and the id of a text each.
var lines: Array[DialogueStep] = []
