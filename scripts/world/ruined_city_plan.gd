class_name RuinedCityPlan
extends RefCounted
## Decides where everything in the two ruined cities stands. The plan is the same every time,
## so the world generator can keep plants off the streets that tools/build_ruined_cities.gd lays.

## Streets run between crossings this far apart: one crossing and four tiles.
const PITCH := 44.2
const TILE := 8.0
const ROAD_END := 157.7
const STREET_HALF := 6.1
const PLAZA_HALF := 14.1
const LOT := 16.0
static var HALF_RUINED := {
	"name": "Sector 07", "center": Landscape.TOWN_CENTER, "radius": Landscape.TOWN_RADIUS,
	"height": Landscape.TOWN_HEIGHT, "style": "green", "seed": 7, "reach": 122.3, "side_reach": 82.3, "plaza": true,
}
static var DESTROYED := {
	"name": "Fallen District", "center": Landscape.WRECK_CENTER, "radius": Landscape.WRECK_RADIUS,
	"height": Landscape.WRECK_HEIGHT, "style": "dusty", "seed": 23, "reach": 66.3, "side_reach": 66.3, "plaza": false,
}
static var CITIES := [HALF_RUINED, DESTROYED]
## Models by how close to the middle they stand.
const TALL := ["tower_twist", "capsules_sky", "tower_lilac", "capsules_white"]
const SHOPS := ["shop_noodles", "shop_radio", "shop_arcade"]
const HOMES := ["pod_white", "pod_teal", "pod_rose", "capsules_white"]
const WRECKS := [
	"wreck_tower_a", "wreck_pod_a", "wreck_capsules", "wreck_shop", "wreck_tower_b", "wreck_pod_b",
]
const CARS := ["car_red", "car_blue", "car_yellow"]
## The leaning tower takes the middle of a whole block.
const TOWER := Vector2(22.1, -22.1)
const CHUNKS := ["chunk_a", "chunk_b", "chunk_c"]
const Landscape = preload("res://scripts/world/landscape_builder.gd")

## Every thing that stands in the city: model name -> transforms, from the city's middle.
var things := {}

var _city: Dictionary
var _rng := RandomNumberGenerator.new()
## Middle and size of each paved strip.
var _paved: Array[Rect2] = []
## Middles of the lots that carry a building.
var _built: Array[Vector2] = []
var _last_model := ""


func _init(city: Dictionary) -> void:
	_city = city
	_rng.seed = city.seed
	_lay_streets()
	_fill_lots()
	if city.plaza:
		_furnish_plaza()
	else:
		_put("leaning_tower", TOWER.x, TOWER.y, 0.5)
		_built.append(TOWER)
		_add_track()
		_wreck_crater()
	_furnish_streets()


## True where a street or a building covers the ground, at world coordinates.
func covers(x: float, z: float) -> bool:
	var here := Vector2(x, z) - (_city.center as Vector2)
	if here.length() > float(_city.radius) + 60.0:
		return false
	for strip in _paved:
		if strip.has_point(here):
			return true
	for lot in _built:
		if absf(here.x - lot.x) < 6.6 and absf(here.y - lot.y) < 6.6:
			return true
	return false


func _put(model: String, x: float, z: float, turn: float = 0.0, size := Vector3.ONE, y: float = 0.0) -> void:
	var basis := Basis(Vector3.UP, turn) * Basis.from_scale(size)
	(things.get_or_add(model, []) as Array).append(Transform3D(basis, Vector3(x, y, z)))


func _pave(low: Vector2, high: Vector2) -> void:
	_paved.append(Rect2(low, high - low))


## Tiles from one distance to another along a line; they stretch a little to fit.
func _lay_street(along_x: bool, line: float, from: float, to: float) -> void:
	var count := maxi(roundi((to - from) / TILE), 1)
	var step := (to - from) / count
	for index in range(count):
		var at := from + (index + 0.5) * step
		var broken := _rng.randf()
		var model := "street_a"
		if _city.plaza:
			model = "street_a" if broken < 0.5 else "street_b" if broken < 0.88 else "street_c"
		else:
			model = "street_b" if broken < 0.4 else "street_c"
		var turn := PI * _rng.randi_range(0, 1) + (0.0 if along_x else PI * 0.5)
		_put(model, at if along_x else line, line if along_x else at, turn, Vector3(step / TILE, 1.0, 1.0))
	if along_x:
		_pave(Vector2(from, line - STREET_HALF), Vector2(to, line + STREET_HALF))
	else:
		_pave(Vector2(line - STREET_HALF, from), Vector2(line + STREET_HALF, to))


func _lay_streets() -> void:
	var lines := [-PITCH, 0.0, PITCH]
	for x: float in lines:
		for z: float in lines:
			var half := STREET_HALF
			if x == 0.0 and z == 0.0 and _city.plaza:
				half = PLAZA_HALF
				_put("plaza", 0.0, 0.0)
			elif not _is_in_crater(x, z, 4.0):
				_put("crossing", x, z, _rng.randi_range(0, 3) * PI * 0.5)
			else:
				continue
			_pave(Vector2(x - half, z - half), Vector2(x + half, z + half))
	for along_x: bool in [true, false]:
		for line: float in lines:
			var middle_gap := PLAZA_HALF if _city.plaza and line == 0.0 else STREET_HALF
			var end: float = _city.reach if line == 0.0 else _city.side_reach
			for side: float in [-1.0, 1.0]:
				for span: Vector2 in [Vector2(middle_gap, PITCH - STREET_HALF), Vector2(PITCH + STREET_HALF, end)]:
					var from := minf(side * span.x, side * span.y)
					var to := maxf(side * span.x, side * span.y)
					var middle := (from + to) * 0.5
					if not _is_in_crater(middle if along_x else line, line if along_x else middle, 9.0):
						_lay_street(along_x, line, from, to)
	if _city.plaza:
		# The broken road that leaves the city.
		_lay_street(true, 0.0, _city.reach, ROAD_END)


func _is_in_crater(x: float, z: float, margin: float) -> bool:
	if _city.plaza:
		return false
	var crater: Vector2 = Landscape.CRATER_OFFSET
	return Vector2(x, z).distance_to(crater) < Landscape.CRATER_RADIUS + margin


## Buildings fill the lots that touch a street, tall ones in the middle, and face the street.
func _fill_lots() -> void:
	var offsets := []
	for band: float in [STREET_HALF, PITCH + STREET_HALF]:
		offsets.append_array([band + LOT * 0.5, band + LOT * 1.5])
	offsets.append(PITCH + STREET_HALF + LOT * 2.5)
	var ends := []
	for offset: float in offsets:
		ends.append_array([-offset, offset])
	var lots: Array[Vector2] = []
	for x: float in ends:
		for z: float in ends:
			lots.append(Vector2(x, z))
	lots.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.length() < b.length())
	for lot in lots:
		var out := lot.length()
		if out > float(_city.radius) - 15.0 or _is_in_crater(lot.x, lot.y, 7.0):
			continue
		if _city.plaza and absf(lot.x) < 20.0 and absf(lot.y) < 20.0:
			continue
		if not _city.plaza and lot.distance_to(TOWER) < 14.0:
			continue
		var door := _door(lot)
		if door < 0.0:
			continue
		var share := out / float(_city.radius)
		if _rng.randf() > lerpf(1.05, 0.62, share):
			_leave_open(lot)
			continue
		_built.append(lot)
		var model := _pick(share)
		_put(model, lot.x, lot.y, door)


## The turn that points a building's front at the nearest street, or -1 with none beside it.
func _door(lot: Vector2) -> float:
	var best := -1.0
	var nearest := STREET_HALF + LOT * 0.5 + 1.0
	for line: float in [-PITCH, 0.0, PITCH]:
		var long: float = _city.reach if line == 0.0 else _city.side_reach
		if absf(lot.y) < long and absf(lot.x - line) < nearest:
			nearest = absf(lot.x - line)
			best = PI * 0.5 if lot.x < line else PI * 1.5
		if absf(lot.x) < long and absf(lot.y - line) < nearest:
			nearest = absf(lot.y - line)
			best = 0.0 if lot.y < line else PI
	return best


func _pick(share: float) -> String:
	var kinds: Array = WRECKS
	if _city.plaza:
		kinds = TALL if share < 0.33 and _rng.randf() < 0.65 else SHOPS if _rng.randf() < 0.42 else HOMES
	var model: String = kinds[_rng.randi_range(0, kinds.size() - 1)]
	if model == _last_model:
		model = kinds[(kinds.find(model) + 1) % kinds.size()]
	_last_model = model
	return model


## A gap between the buildings: rubble, a broken wall, and something left behind.
func _leave_open(lot: Vector2) -> void:
	_put("heap_large" if _rng.randf() < 0.6 else "heap_small", lot.x + _rng.randf_range(-3, 3), lot.y + _rng.randf_range(-3, 3), _turn())
	_put("wall_white" if _rng.randf() < 0.5 else "wall_teal", lot.x + _rng.randf_range(-3, 3), lot.y - 5.5, _rng.randf_range(-0.2, 0.2))
	for index in range(3):
		_put(CHUNKS[index], lot.x + _rng.randf_range(-6, 6), lot.y + _rng.randf_range(-4, 6), _turn(), _any_size())


func _furnish_plaza() -> void:
	_put("beacon", 0.0, 0.0, 0.4, Vector3.ONE, 0.15)
	for index in range(4):
		var angle := PI * 0.25 + index * PI * 0.5
		var out := Vector2(cos(angle), sin(angle))
		_put("bench", out.x * 12.6, out.y * 12.6, -angle + PI * 0.5, Vector3.ONE, 0.17)
		_put("kiosk", out.x * 19.5, out.y * 19.5, -angle - PI * 0.5)
		_put("heap_small" if index % 2 else "wall_white", out.x * 25.0, out.y * 25.0, _turn())
	_put("billboard", -17.6, -21.0, 0.75)
	_put("car_blue", 8.5, 9.4, 0.9, Vector3.ONE, 0.17)


## A raised line follows a street of the second city. Part of it is down, and so is its carriage.
func _add_track() -> void:
	for index in range(11):
		var x := -80.0 + index * 16.0
		if index in [4, 8]:
			continue
		var broken := index in [3, 5, 7, 9]
		# A broken end points at the gap.
		var turn := PI if index in [5, 9] else 0.0
		_put("maglev_broken" if broken else "maglev", x, PITCH, turn)
	_put("tram", -15.0, PITCH - 0.6, 0.42, Vector3.ONE, 0.05)


func _wreck_crater() -> void:
	var crater: Vector2 = Landscape.CRATER_CENTER - (_city.center as Vector2)
	for index in range(16):
		var angle := TAU * index / 16.0 + _rng.randf_range(-0.12, 0.12)
		var out := Landscape.CRATER_RADIUS * _rng.randf_range(0.95, 1.2)
		var model: String = ["heap_small", "chunk_c", "chunk_a", "heap_large"][index % 4]
		_put(model, crater.x + cos(angle) * out, crater.y + sin(angle) * out, _turn(), _any_size())
	_put("car_yellow", crater.x - 4.0, crater.y + 3.0, 0.7, Vector3.ONE, -Landscape.CRATER_DEPTH * 0.86)


## Lamps, wrecks, and barriers along each paved strip, with the middle left open to walk.
func _furnish_streets() -> void:
	var bent := 0.2 if _city.plaza else 0.75
	for strip: Rect2 in _paved.duplicate():
		if strip.size.x < 13.0 and strip.size.y < 13.0 or strip.size.x > 25.0 and strip.size.y > 25.0:
			continue
		var along_x := strip.size.x > strip.size.y
		var length := maxf(strip.size.x, strip.size.y)
		var side := 1.0 if _rng.randf() < 0.5 else -1.0
		var at := 4.0
		while at < length - 2.0:
			_put_beside(strip, along_x, at, side * 4.3, "lamp_bent" if _rng.randf() < bent else "lamp", side, 0.17)
			side = -side
			at += 12.0
		for index in range(maxi(int(length / 12.0), 1)):
			at = _rng.randf_range(3.0, length - 3.0)
			side = 1.0 if _rng.randf() < 0.5 else -1.0
			var roll := _rng.randf()
			if roll < 0.4:
				var turn := _rng.randf_range(-0.5, 0.5) + (0.0 if along_x else PI * 0.5) + (PI if side > 0.0 else 0.0)
				var place := _beside(strip, along_x, at, side * 2.0)
				_put(CARS[_rng.randi_range(0, 2)], place.x, place.y, turn, Vector3.ONE, 0.05)
			elif roll < 0.6:
				_put_beside(strip, along_x, at, side * 1.6, "barrier", side, 0.05, PI * 0.5 + _rng.randf_range(-0.3, 0.3))
				_put_beside(strip, along_x, at + 1.2, side * 3.0, "cone", side, 0.05)
				_put_beside(strip, along_x, at - 1.0, side * 0.4, "cone", side, 0.05)
			elif roll < 0.72:
				_put_beside(strip, along_x, at, side * 5.4, "kiosk", side, 0.17, PI * 0.5)
			elif roll < 0.82:
				_put_beside(strip, along_x, at, side * 5.2, "bench", side, 0.17, PI * 0.5)
			elif roll < 0.9:
				_put_beside(strip, along_x, at, side * 4.6, "road_sign", side, 0.17, PI * 0.5)
			else:
				_put_beside(strip, along_x, at, side * 5.6, "relay_pylon", side, 0.17)
		for index in range(int(length / (9.0 if _city.plaza else 5.0))):
			var place := _beside(strip, along_x, _rng.randf_range(1.0, length - 1.0), _rng.randf_range(-5.5, 5.5))
			_put(CHUNKS[_rng.randi_range(0, 2)], place.x, place.y, _turn(), _any_size() * 0.8, 0.05)


func _beside(strip: Rect2, along_x: bool, at: float, off: float) -> Vector2:
	var middle := strip.get_center()
	return Vector2(strip.position.x + at, middle.y + off) if along_x else Vector2(middle.x + off, strip.position.y + at)


## Puts something beside a street, with its local X towards the road, turned by extra.
func _put_beside(
	strip: Rect2, along_x: bool, at: float, off: float, model: String, side: float, y: float, extra: float = 0.0
) -> void:
	var place := _beside(strip, along_x, at, off)
	var turn := (PI * 0.5 if side > 0.0 else -PI * 0.5) if along_x else (PI if side > 0.0 else 0.0)
	_put(model, place.x, place.y, turn + extra, Vector3.ONE, y)


func _turn() -> float:
	return _rng.randf_range(0.0, TAU)


func _any_size() -> Vector3:
	return Vector3.ONE * _rng.randf_range(0.7, 1.25)
