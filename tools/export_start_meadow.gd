extends SceneTree
## Writes the heights of the start meadow for tools/shape_land.py, which keeps them.
## godot --headless --path . --script res://tools/export_start_meadow.gd

const SOURCE := "res://resources/world/start_meadow.res"
const TARGET := "res://.asset_cache/world/meadow.f32"


func _initialize() -> void:
	var region := load(SOURCE) as Resource
	var heights := (region.get("height_map") as Image).duplicate() as Image
	heights.convert(Image.FORMAT_RF)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TARGET.get_base_dir()))
	FileAccess.open(TARGET, FileAccess.WRITE).store_buffer(heights.get_data())
	print("Meadow: %d x %d" % [heights.get_width(), heights.get_height()])
	quit()
