class_name MapMark
extends RefCounted
## One thing on the map: a place of the world, a pin of the player, or a thing that marks
## itself, such as a camp.

const PIN := &"pin"
const SHAPES: Array[StringName] = [&"flag", &"star", &"cross", &"ring", &"drop"]
const COLORS: Array[Color] = [
	Color(0.96, 0.96, 0.93), Color(0.35, 0.82, 1.0), Color(1.0, 0.56, 0.22), Color(1.0, 0.5, 0.78), Color(0.72, 0.56, 1.0),
]
## Groups that the legend can hide, with the kinds in each.
const GROUPS: Dictionary[StringName, Array] = {
	&"cities": [&"city", &"beacon", &"tower", &"crater"],
	&"summits": [&"summit", &"viewpoint", &"landmark", &"world_tree", &"sky_island"],
	&"water": [&"fall", &"lake", &"ice", &"mouth", &"island"],
	&"ways": [&"house", &"start", &"bridge"],
	&"enemies": [&"camp", &"leader", &"enemy"],
	&"pins": [PIN],
}
## Small places wait until the map is this close, in pixels for each metre. The whole world
## shows only what one travels to or fights at.
const NEEDS_SCALE: Dictionary[StringName, float] = {
	&"beacon": 0.95, &"tower": 0.95, &"crater": 0.95, &"bridge": 0.6, &"landmark": 0.3,
	&"summit": 0.3, &"viewpoint": 0.3, &"fall": 0.4, &"lake": 0.3, &"ice": 0.3, &"mouth": 0.4, &"island": 0.3,
}

var id: String
var kind: StringName
var title: String
## The ground at the mark. Things that move are followed through `node`.
var point: Vector3
## The player counts as there within this many metres.
var reach: float = 40.0
## Firm ground to arrive on and what to look at from there, or INF: then a landing is sought.
var landing := Vector3.INF
var facing := Vector3.INF
var shape: int = 0
var tint: int = 0
var node: WeakRef


func _init(of_kind: StringName, name: String, at: Vector3, near: float = 40.0) -> void:
	kind = of_kind
	title = name
	point = at
	reach = near
	id = "%s:%d:%d" % [kind, roundi(at.x), roundi(at.z)]


func is_pin() -> bool:
	return kind == PIN


func place() -> Vector2:
	return MapLand.place_of(point)


func color() -> Color:
	return COLORS[tint] if is_pin() else (UiStyle.RED if group() == &"enemies" else UiStyle.PAPER)


func group() -> StringName:
	return group_of(kind)


static func group_of(kind: StringName) -> StringName:
	for name in GROUPS:
		if kind in GROUPS[name]:
			return name
	return &""
