extends SceneTree
## Makes the climate map of the world from its painted ground and its water.
## Run it again whenever the terrain is generated anew:
## godot --headless --path . --script res://tools/build_climate_map.gd

const REGION := "res://scenes/world/regions/validation_meadow.tscn"
const SIDE := 256
const SNOW_LAYER := 3
const SAND_LAYER := 4
const RED_ROCK_LAYER := 5
## Sand west of this line is a beach, not the desert.
const DESERT_WEST_EDGE := 540.0
const SEA_LEVEL := -6.0
## How far a climate reaches past its own ground: blur radius in metres, applied three times.
const LAND_REACH := 56.0
const WATER_REACH := 24.0
const SEA_REACH := 72.0


func _initialize() -> void:
	_build.call_deferred()


func _build() -> void:
	var region := (load(REGION) as PackedScene).instantiate()
	root.add_child(region)
	await process_frame
	var terrain := region.get_node(^"TerrainRoot/Terrain3D")
	var data := terrain.get("data") as Object
	var maps: Array[PackedFloat32Array] = []
	for _map in range(4):
		var map := PackedFloat32Array()
		map.resize(SIDE * SIDE)
		maps.append(map)
	var cell := ClimateField.SIZE / SIDE
	for index in range(SIDE * SIDE):
		var place: Vector3 = Vector3(index % SIDE + 0.5, 0.0, index / SIDE + 0.5) * cell
		place += Vector3(ClimateField.ORIGIN, 0.0, ClimateField.ORIGIN)
		var ground: Vector3 = data.call("get_texture_id", place)
		var height: float = data.call("get_height", place)
		maps[0][index] = _share(ground, SNOW_LAYER)
		if place.x > DESERT_WEST_EDGE:
			maps[1][index] = maxf(_share(ground, SAND_LAYER), _share(ground, RED_ROCK_LAYER))
		maps[2][index] = 1.0 if WaterSurface.highest_level_at(self, place) > height else 0.0
		maps[3][index] = 1.0 if height < SEA_LEVEL else 0.0
	# Rock faces carry neither snow nor sand; closing the gaps keeps a mountain in its climate.
	for map in range(2):
		maps[map] = _blurred(_spread(maps[map]), roundi(LAND_REACH / cell))
	maps[2] = _blurred(maps[2], roundi(WATER_REACH / cell))
	maps[3] = _blurred(maps[3], roundi(SEA_REACH / cell))
	var image := Image.create_empty(SIDE, SIDE, false, Image.FORMAT_RGBA8)
	for index in range(SIDE * SIDE):
		var color := Color(maps[0][index], maps[1][index], minf(maps[2][index] * 1.6, 1.0), smoothstep(0.02, 0.5, maps[3][index]))
		image.set_pixel(index % SIDE, index / SIDE, color)
	var error := ResourceSaver.save(ImageTexture.create_from_image(image), ClimateField.MAP_PATH, ResourceSaver.FLAG_COMPRESS)
	print("Climate map: ", error_string(error))
	region.queue_free()
	await process_frame
	quit(error)


static func _share(ground: Vector3, layer: int) -> float:
	if is_nan(ground.x):
		return 0.0
	var base := 1.0 - ground.z if int(ground.x) == layer else 0.0
	return base + (ground.z if int(ground.y) == layer else 0.0)


## Lifts places among strong neighbours up to them, and leaves lone patches alone.
static func _spread(map: PackedFloat32Array) -> PackedFloat32Array:
	var around := _blurred(map, 3)
	for index in range(map.size()):
		map[index] = maxf(map[index], smoothstep(0.25, 0.6, around[index]))
	return map


## Three box blurs along both axes, which come close to a soft round brush.
static func _blurred(map: PackedFloat32Array, radius: int) -> PackedFloat32Array:
	for _pass in range(3):
		for step: Vector2i in [Vector2i(1, SIDE), Vector2i(SIDE, 1)]:
			var out := PackedFloat32Array()
			out.resize(map.size())
			for line in range(SIDE):
				var start := line * step.y
				var total := 0.0
				for at in range(-radius, radius + 1):
					total += map[start + clampi(at, 0, SIDE - 1) * step.x]
				for at in range(SIDE):
					out[start + at * step.x] = total / (radius * 2 + 1)
					total += map[start + mini(at + radius + 1, SIDE - 1) * step.x]
					total -= map[start + maxi(at - radius, 0) * step.x]
			map = out
	return map
