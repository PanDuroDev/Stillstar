class_name FilmShot
extends RefCounted
## One picture of a film: where the camera goes, what hour it is, who stands there, which
## lights move, and what is said. All places are metres from a place of the world, or, when
## they are heights of the camera, above that place's ground.

enum Enter { CUT, BLACK, WHITE }

## Somebody in the picture.
class Part:
	var who: StringName
	var from: Vector3
	var to: Vector3
	## Which way she faces, in degrees; 0 looks towards +z.
	var facing: float = 0.0
	var clip: StringName
	var face: StringName = &"Calm"
	## What her eyes follow: a point like the others, or another person.
	var gaze := Vector3.INF
	var watches: StringName
	var is_armed: bool = false
	## Her heights are above the ground instead of on it: the Tree has her.
	var is_lifted: bool = false


## Lights that go from one place to another: a falling star, a lamp, or a hundred lanterns.
class Glow:
	var from: Vector3
	var to: Vector3
	var size: float = 1.0
	var tone := Color.WHITE
	## Seconds from the beginning of the shot, and how long the way takes.
	var start: float = 0.0
	var time: float = 1.0
	var count: int = 1
	## The lanterns of a group are strewn over a box of this size.
	var spread := Vector3.ZERO
	var has_tail: bool = false


## A line with the moment it begins at the earliest; it always waits for the one before.
class Line:
	var step: DialogueStep
	var at: float = 0.0


## A place of resources/world/places.tres.
var place: String
## Whose ground the heights of the camera are measured from, and whose face is lit. Without
## one they are measured from the place.
var subject: StringName
var from: Vector3
var to: Vector3
var look: Vector3
var look_to: Vector3
var fov: float = 50.0
var fov_to: float = 50.0
var hour: float = 12.0
var weather: StringName = &"clear"
var seconds: float = 5.0
var enter := Enter.CUT
## Seconds in which the picture comes, and in which it goes to black at the end.
var fade_in: float = 0.0
var fade_out: float = 0.0
var parts: Array[Part] = []
var glows: Array[Glow] = []
var lines: Array[Line] = []
## Sounds of the combat folder: name -> second.
var sounds: Dictionary[StringName, float] = {}
## Words on black instead of a picture: a small line and a large one.
var card: Array[StringName] = []
