class_name HudCompass
extends HudPart
## A strip at the top: the way the view looks, the cities, and the name of the area. It goes
## away when the player stands still and during a fight.

const EXTENT := Vector2(500.0, 74.0)
## Half of the strip shows this many degrees.
const HALF_VIEW := 80.0
const LETTERS := {0: "N", 90: "E", 180: "S", 270: "W"}
const NAMING_ANGLE := 9.0

var area: String = ""

var _heading: float = 0.0
var _place := Vector3.ZERO


func _init() -> void:
	super()
	pin(Vector2(0.5, 0.0), Vector2(-EXTENT.x * 0.5, 18.0), EXTENT)


## Degrees clockwise from north, which is -Z.
static func heading_of(way: Vector3) -> float:
	return fposmod(rad_to_deg(atan2(way.x, -way.z)), 360.0)


func update(delta: float, wanted: float, heading: float, place: Vector3) -> void:
	_heading = heading
	_place = place
	refresh(delta, wanted, [roundi(heading * 5.0), area, roundi(place.x / 4.0), roundi(place.z / 4.0)])


func _draw() -> void:
	var middle := EXTENT.x * 0.5
	UiStyle.slab(self, Rect2(0.0, 0.0, EXTENT.x, 32.0), Color(UiStyle.INK, 0.55))
	for step in range(24):
		var angle := step * 15
		var x := _x_of(angle)
		if is_nan(x):
			continue
		var fade := 1.0 - pow(absf(x - middle) / middle, 4.0)
		if angle in LETTERS:
			var letter: String = LETTERS[angle]
			var tone := UiStyle.LIME if angle == 0 else UiStyle.PAPER
			UiStyle.write(self, Vector2(x - UiStyle.text_width(letter, 22) * 0.5, 24.0), letter, 22, Color(tone, fade))
		else:
			var high := 11.0 if angle % 45 == 0 else 6.0
			draw_line(Vector2(x, 16.0 - high * 0.5), Vector2(x, 16.0 + high * 0.5), Color(UiStyle.PAPER, 0.75 * fade), 2.0)
	var below := area.to_upper()
	for city: Node3D in get_tree().get_nodes_in_group(AreaTracker.CITY_GROUP):
		var gap := city.global_position - _place
		gap.y = 0.0
		var x := _x_of(heading_of(gap))
		var name := str(city.get_meta(&"area_name", ""))
		if is_nan(x) or name == area:
			continue
		UiStyle.rimmed(self, PackedVector2Array([
			Vector2(x, 24.0), Vector2(x + 7.0, 31.0), Vector2(x, 38.0), Vector2(x - 7.0, 31.0)
		]), UiStyle.PAPER)
		if absf(x - middle) < NAMING_ANGLE / HALF_VIEW * middle:
			below = "%s   %d M" % [name.to_upper(), roundi(gap.length() / 10.0) * 10]
	draw_colored_polygon(PackedVector2Array([
		Vector2(middle, 9.0), Vector2(middle - 6.0, -2.0), Vector2(middle + 6.0, -2.0)
	]), UiStyle.LIME)
	UiStyle.write(self, Vector2(middle - UiStyle.text_width(below, 20) * 0.5, 62.0), below, 20, UiStyle.PAPER, 8)


## Where an angle lies on the strip, or NAN outside it.
func _x_of(angle: float) -> float:
	var off := wrapf(angle - _heading, -180.0, 180.0)
	return EXTENT.x * 0.5 * (1.0 + off / HALF_VIEW) if absf(off) < HALF_VIEW - 5.0 else NAN
