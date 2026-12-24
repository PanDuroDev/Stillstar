class_name MapView
extends RefCounted
## Which part of the world a map shows, and the way between places in the world and points on
## the screen. North is up and lies towards -Z.

## Pixels for each metre when the map is as large as it gets.
const LARGEST := 4.0
## Room left around the whole world when the map is as small as it gets.
const ROOM := 0.97

## The land there is to see.
var world := Rect2(-1024.0, -1024.0, 2048.0, 2048.0)
## The part of the screen whose middle is the middle of the view.
var frame := Rect2(0.0, 0.0, 1600.0, 900.0):
	set(value):
		frame = value
		settle()
var middle := Vector2.ZERO
## A cross in the middle has to reach every place, so then the view may pass the edge.
var is_loose: bool = false
var scale: float = 1.0


func smallest() -> float:
	return minf(frame.size.x, frame.size.y) * ROOM / world.size.x


func to_screen(place: Vector2) -> Vector2:
	return frame.get_center() + (place - middle) * scale


func to_world(point: Vector2) -> Vector2:
	return middle + (point - frame.get_center()) / scale


func pan(pixels: Vector2) -> void:
	middle -= pixels / scale
	settle()


## The place under `point` stays under it, unless the edge of the world is in the way.
func zoom(factor: float, point: Vector2) -> void:
	var held := to_world(point)
	scale = clampf(scale * factor, smallest(), LARGEST)
	middle = held - (point - frame.get_center()) / scale
	settle()


## Keeps the scale in its limits and the world in the frame.
func settle() -> void:
	scale = clampf(scale, smallest(), LARGEST)
	if is_loose:
		middle = middle.clamp(world.position, world.end)
		return
	var half := frame.size * 0.5 / scale
	for axis in range(2):
		var low := world.position[axis] + half[axis]
		var high := world.end[axis] - half[axis]
		middle[axis] = clampf(middle[axis], low, high) if low < high else world.get_center()[axis]
