class_name MapJournal
extends RefCounted
## What the player knows and wrote on the map: open land, found places, pins, the chosen
## target, and hidden groups. It has a file of its own, and damaged data never stops the game:
## every part that makes sense is kept, and the rest is left out.

const FILE := "user://world_map.json"
const VERSION := 1
## Open land is kept in square cells about this wide.
const CELL := 32.0
const MOST_PINS := 100
const LONGEST_NAME := 24
const LARGEST_FILE := 4194304

## The land that this journal is about. Set it before anything else.
var world := Rect2(-1024.0, -1024.0, 2048.0, 2048.0):
	set(value):
		world = value
		side = clampi(ceili(world.size.x / CELL), 1, 1024)
		_cells = PackedByteArray()
		_cells.resize(side * side)
		land_version += 1
## Cells along one side.
var side: int = 64
var pins: Array[MapMark] = []
var target: String = ""
var hidden: Array[StringName] = []
## True while something waits to be written.
var is_changed: bool = false
## Counts up with every newly opened cell.
var land_version: int = 0

var _cells := PackedByteArray()
var _found: Dictionary[String, bool] = {}
var _next_pin: int = 1


func _init() -> void:
	_cells.resize(side * side)


# --- Land and places ----------------------------------------------------------------


func _cell() -> float:
	return world.size.x / side


## Opens the land around a place. True if any of it was closed before.
func open_land(place: Vector2, radius: float) -> bool:
	var at := (place - world.position) / _cell()
	var reach := ceili(radius / _cell()) + 1
	var is_new := false
	for y in range(maxi(floori(at.y) - reach, 0), mini(floori(at.y) + reach + 1, side)):
		for x in range(maxi(floori(at.x) - reach, 0), mini(floori(at.x) + reach + 1, side)):
			var gap := Vector2(x + 0.5, y + 0.5).distance_to(at) * _cell()
			var value := roundi(clampf((radius - gap) / _cell() + 0.5, 0.0, 1.0) * 255.0)
			if value > _cells[y * side + x]:
				_cells[y * side + x] = value
				is_new = true
	if is_new:
		land_version += 1
		is_changed = true
	return is_new


func is_open(place: Vector2) -> bool:
	var cell := Vector2i(((place - world.position) / _cell()).floor())
	if cell.x < 0 or cell.y < 0 or cell.x >= side or cell.y >= side:
		return false
	return _cells[cell.y * side + cell.x] > 127


## Share of the world that is open, 0 to 1.
func open_share() -> float:
	var count := 0
	for value in _cells:
		count += 1 if value > 127 else 0
	return float(count) / _cells.size()


func veil() -> Image:
	return Image.create_from_data(side, side, false, Image.FORMAT_R8, _cells)


func find(id: String) -> bool:
	if is_found(id):
		return false
	_found[id] = true
	is_changed = true
	return true


func is_found(id: String) -> bool:
	return id in _found


# --- Pins ---------------------------------------------------------------------------


## Null when there is no more room or the place is outside the world.
func add_pin(point: Vector3, name: String = "", shape: int = 0, tint: int = 0) -> MapMark:
	if pins.size() >= MOST_PINS or not point.is_finite() or not world.has_point(MapLand.place_of(point)):
		return null
	var pin := MapMark.new(MapMark.PIN, "", point, 8.0)
	pin.id = "pin:%d" % _next_pin
	_next_pin += 1
	pin.shape = clampi(shape, 0, MapMark.SHAPES.size() - 1)
	pin.tint = clampi(tint, 0, MapMark.COLORS.size() - 1)
	pins.append(pin)
	rename(pin, name)
	return pin


func rename(pin: MapMark, name: String) -> void:
	var clean := ""
	for letter in name.strip_edges():
		if letter.unicode_at(0) >= 32 and letter.unicode_at(0) != 127:
			clean += letter
	pin.title = clean.left(LONGEST_NAME).strip_edges()
	if pin.title.is_empty():
		pin.title = "Pin"
	is_changed = true


func change_pin(pin: MapMark, shape: int, tint: int) -> void:
	pin.shape = posmod(shape, MapMark.SHAPES.size())
	pin.tint = posmod(tint, MapMark.COLORS.size())
	is_changed = true


func remove_pin(pin: MapMark) -> void:
	pins.erase(pin)
	if target == pin.id:
		target = ""
	is_changed = true


func hide_group(group: StringName, is_hidden: bool) -> void:
	hidden.erase(group)
	if is_hidden:
		hidden.append(group)
	is_changed = true


# --- The file -----------------------------------------------------------------------


## The new file takes the place of the old one only once it is whole.
func save(path: String = FILE) -> Error:
	var rows: Array[Dictionary] = []
	for pin in pins:
		rows.append({
			"x": snappedf(pin.point.x, 0.1), "y": snappedf(pin.point.y, 0.1), "z": snappedf(pin.point.z, 0.1),
			"name": pin.title, "shape": pin.shape, "color": pin.tint, "is_target": pin.id == target,
		})
	var text := JSON.stringify({
		"version": VERSION, "world": [world.position.x, world.position.y, world.size.x], "land": Marshalls.raw_to_base64(_cells), "found": _found.keys(),
		"pins": rows, "target": "" if target.begins_with("pin:") else target, "hidden": hidden,
	}, "\t")
	var file := FileAccess.open(path + ".new", FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(text)
	var error := file.get_error()
	file.close()
	if error == OK:
		error = DirAccess.rename_absolute(path + ".new", path)
	is_changed = is_changed and error != OK
	return error


## A file that cannot be read at all is put aside, not written over.
func restore(path: String = FILE) -> void:
	if not FileAccess.file_exists(path):
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return
	var json := JSON.new()
	var is_read := file.get_length() <= LARGEST_FILE and json.parse(file.get_as_text()) == OK and json.data is Dictionary
	file.close()
	if not is_read:
		DirAccess.rename_absolute(path, path + ".broken")
		push_warning("The map's file could not be read and was put aside as %s.broken." % path)
		return
	_take(json.data)


func _take(data: Dictionary) -> void:
	# Land and places of another world mean nothing in this one; pins inside it stay.
	var is_same := _list(data, "world") == [world.position.x, world.position.y, world.size.x]
	if is_same and data.get("land") is String:
		var cells := Marshalls.base64_to_raw(data.land) if _is_base64(data.land) else PackedByteArray()
		if cells.size() == _cells.size():
			_cells = cells
			land_version += 1
	for id: Variant in _list(data, "found") if is_same else []:
		if id is String and (id as String).length() < 64:
			_found[id] = true
	target = str(data.target).left(64) if data.get("target") is String else ""
	for row: Variant in _list(data, "pins"):
		if not row is Dictionary or not (row.get("x") is float and row.get("z") is float):
			continue
		var name: String = row.name if row.get("name") is String else ""
		var height := _number(row, "y")
		var pin := add_pin(Vector3(row.x, height, row.z), name, int(_number(row, "shape")), int(_number(row, "color")))
		if pin != null and row.get("is_target") is bool and row.is_target:
			target = pin.id
	for group: Variant in _list(data, "hidden"):
		if group is String and StringName(group) in MapMark.GROUPS and not StringName(group) in hidden:
			hidden.append(StringName(group))
	is_changed = false


static func _list(data: Dictionary, key: String) -> Array:
	return data[key] if data.get(key) is Array else []


static func _number(row: Dictionary, key: String) -> float:
	return clampf(row[key], -10000.0, 10000.0) if row.get(key) is float and is_finite(row[key]) else 0.0


static func _is_base64(text: String) -> bool:
	var pattern := RegEx.create_from_string("^[A-Za-z0-9+/]+={0,2}$")
	return text.length() % 4 == 0 and pattern.search(text) != null
