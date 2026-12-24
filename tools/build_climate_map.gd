extends SceneTree
## Packs the climate map and the two maps of district colours that tools/plant_world.py made.
## Run it again whenever the world is planted anew:
## godot --headless --path . --script res://tools/build_climate_map.gd

const CACHE := "res://.asset_cache/world"
const SIDE := 512
const MAPS := {
	"climate.u8": ClimateField.MAP_PATH, "crowns.u8": ClimateField.CROWNS_PATH, "fields.u8": ClimateField.FIELDS_PATH,
}


func _initialize() -> void:
	for file: String in MAPS:
		var bytes := FileAccess.get_file_as_bytes(CACHE.path_join(file))
		if bytes.size() != SIDE * SIDE * 4:
			push_error("%s is missing. Run tools/plant_world.py first." % file)
			quit(1)
			return
		var image := Image.create_from_data(SIDE, SIDE, false, Image.FORMAT_RGBA8, bytes)
		var error := ResourceSaver.save(ImageTexture.create_from_image(image), MAPS[file], ResourceSaver.FLAG_COMPRESS)
		print(MAPS[file], ": ", error_string(error))
		if error != OK:
			quit(1)
			return
	quit()
