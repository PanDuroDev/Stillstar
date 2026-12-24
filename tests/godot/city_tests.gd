extends SceneTree
## Checks the plans of both ruined cities: nothing stands inside something else, every street has
## a free lane, and the city thins out towards an uneven edge.

const Plan = preload("res://scripts/world/ruined_city_plan.gd")
## Cells of half a metre that two things may share, for what turning does to a grid.
const TOLERANCE := 2

var _checks := 0
var _failures := 0


func _initialize() -> void:
	for city: Dictionary in Plan.CITIES:
		var plan := Plan.new(city)
		_test_overlaps(city, plan)
		_test_lanes(city, plan)
		_test_shape(city, plan)
		_test_same(city, plan)
	_test_overlap_is_seen()
	print("%d assertions, %d failures" % [_checks, _failures])
	quit(1 if _failures else 0)


func _expect(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL: " + message)


## Every pair of things that share ground, as [first, second, cells].
func _shared(things: Dictionary) -> Array:
	var owners := {}
	var pairs := {}
	for model: String in things:
		if model in Plan.FLAT:
			continue
		for index in range(things[model].size()):
			var place: Transform3D = things[model][index]
			var id := "%s %d at %s" % [model, index, place.origin.snapped(Vector3.ONE * 0.1)]
			var cells := Plan.cells_at(model, place)
			for cell: Vector2i in cells:
				for other: String in owners.get(cell, []):
					var key := [other, id]
					pairs[key] = int(pairs.get(key, 0)) + 1
				(owners.get_or_add(cell, []) as Array).append(id)
	var found := []
	for key: Array in pairs:
		found.append([key[0], key[1], pairs[key]])
	return found


func _test_overlaps(city: Dictionary, plan: RefCounted) -> void:
	var buildings: Array = Plan.TALL + Plan.SHOPS + Plan.HOMES + Plan.WRECKS
	for pair: Array in _shared(plan.things):
		var first := String(pair[0]).get_slice(" ", 0)
		var second := String(pair[1]).get_slice(" ", 0)
		if [first, second] in Plan.TOGETHER or [second, first] in Plan.TOGETHER:
			continue
		var allowed := TOLERANCE
		if first in buildings and second in buildings:
			allowed += Plan.RUBBLE_CELLS
		_expect(int(pair[2]) <= allowed, "%s: %s stands in %s (%d cells)" % [city.name, pair[0], pair[1], pair[2]])


## Three metres of every street are free from end to end.
func _test_lanes(city: Dictionary, plan: RefCounted) -> void:
	var taken := {}
	for model: String in plan.things:
		if model in Plan.FLAT or model == "beacon":
			continue
		for place: Transform3D in plan.things[model]:
			for cell: Vector2i in Plan.cells_at(model, place):
				taken[cell] = model
	_expect(plan.lanes.size() > 20, "%s has streets" % city.name)
	for lane: Array in plan.lanes:
		var from: Vector2 = lane[0]
		var to: Vector2 = lane[1]
		var aside := (to - from).normalized().orthogonal()
		var hit := ""
		for step in range(int(from.distance_to(to) * 2.0) + 1):
			for off: float in [-1.5, -1.0, -0.5, 0.0, 0.5, 1.0, 1.5]:
				var at := from.move_toward(to, step * 0.5) + aside * off
				hit = taken.get(Vector2i((at / Plan.CELL).floor()), hit)
		_expect(hit.is_empty(), "%s: %s stands in the lane from %s to %s" % [city.name, hit, from, to])


func _test_shape(city: Dictionary, plan: RefCounted) -> void:
	var radius: float = city.radius
	var spans: Array[float] = []
	for end: Vector4 in plan.ends:
		var out := Vector2(end.x, end.y).length()
		spans.append(out)
		_expect(out < radius, "%s: the street that ends at %.0f m stays on level ground" % [city.name, out])
	_expect(spans.max() - spans.min() > 15.0, "%s has an uneven outline" % city.name)
	# Houses for each hectare, near the middle and at the edge.
	var inner := 0
	var outer := 0
	for model: String in Plan.TALL + ["shop_noodles", "shop_radio", "shop_arcade", "pod_white", "pod_teal", "pod_rose"] + Plan.WRECKS:
		for place: Transform3D in plan.things.get(model, []):
			if Vector2(place.origin.x, place.origin.z).length() < radius * 0.6:
				inner += 1
			else:
				outer += 1
	_expect(inner / 0.36 > outer / 0.64 * 1.5, "%s is denser in the middle: %d and %d houses" % [city.name, inner, outer])
	for quarter in range(8):
		var way := Vector2.from_angle(quarter * TAU / 8.0) * radius * 0.55
		var covered := 0
		for x in range(-12, 13, 3):
			for z in range(-12, 13, 3):
				var at: Vector2 = city.center + way + Vector2(x, z)
				covered += int(plan.covers(at.x, at.y))
		if city.plaza or way.distance_to(Plan.Landscape.CRATER_OFFSET) > 40.0:
			_expect(covered > 20, "%s has no empty side to %s" % [city.name, way])


func _test_same(city: Dictionary, plan: RefCounted) -> void:
	_expect(Plan.new(city).things == plan.things, "%s is the same every time" % city.name)


## The check itself must notice two things in one place.
func _test_overlap_is_seen() -> void:
	var here := Transform3D(Basis.IDENTITY, Vector3(3, 0, 4))
	_expect(_shared({"kiosk": [here], "bench": [here]}).size() == 1, "an overlap is noticed")
	_expect(_shared({"kiosk": [here], "bench": [here.translated(Vector3(9, 0, 0))]}).is_empty(), "things apart are fine")
