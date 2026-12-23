extends SceneTree
## Packs the Poly Haven terrain maps cached by tools/fetch_free_assets.py into
## the channel layout Terrain3D expects:
##   <id>_albedo_height.png  RGB albedo, A height (displacement)
##   <id>_normal_rough.png   RGB OpenGL normal, A roughness
## Run: godot --headless --path . --script res://tools/pack_terrain_textures.gd

const CACHE_ROOT := "res://.asset_cache/terrain"
const OUTPUT_ROOT := "res://assets/terrain"
const TEXTURE_IDS: PackedStringArray = ["rocky_terrain_02", "forest_ground_04", "rock_face_03"]

## Terrain3D reads these as raw packed data, so Godot must not treat them as
## normal maps (RGTC would drop the alpha channel) and must build mipmaps.
const IMPORT_TEMPLATE := """[remap]

importer="texture"
type="CompressedTexture2D"

[params]

compress/mode=2
compress/high_quality=false
compress/normal_map=2
compress/channel_pack=0
mipmaps/generate=true
detect_3d/compress_to=0
"""


func _initialize() -> void:
	var failed := false
	for texture_id in TEXTURE_IDS:
		if not _pack(texture_id):
			failed = true
	quit(1 if failed else 0)


func _pack(texture_id: String) -> bool:
	var source := CACHE_ROOT.path_join(texture_id).path_join(texture_id)
	var albedo := _load(source + "_diffuse.jpg")
	var height := _load(source + "_displacement.png")
	var normal := _load(source + "_nor_gl.jpg")
	var rough := _load(source + "_rough.jpg")
	if albedo == null or height == null or normal == null or rough == null:
		return false

	var size := albedo.get_size()
	for image in [height, normal, rough]:
		if image.get_size() != size:
			image.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)

	var albedo_height := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	var normal_rough := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	for y in range(size.y):
		for x in range(size.x):
			var color := albedo.get_pixel(x, y)
			color.a = height.get_pixel(x, y).r
			albedo_height.set_pixel(x, y, color)
			var packed_normal := normal.get_pixel(x, y)
			packed_normal.a = rough.get_pixel(x, y).r
			normal_rough.set_pixel(x, y, packed_normal)

	var output := OUTPUT_ROOT.path_join(texture_id)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output))
	for pair in [[albedo_height, "_albedo_height.png"], [normal_rough, "_normal_rough.png"]]:
		var path: String = output.path_join(texture_id + pair[1])
		var error: Error = (pair[0] as Image).save_png(path)
		if error != OK:
			push_error("Could not save %s: %s" % [path, error_string(error)])
			return false
		var import_file := FileAccess.open(path + ".import", FileAccess.WRITE)
		import_file.store_string(IMPORT_TEMPLATE)
		import_file.close()
		print("Packed ", path)
	return true


func _load(path: String) -> Image:
	var image := Image.load_from_file(ProjectSettings.globalize_path(path))
	if image == null or image.is_empty():
		push_error("Missing terrain source map %s. Run tools/fetch_free_assets.py first." % path)
		return null
	if image.is_compressed():
		image.decompress()
	image.convert(Image.FORMAT_RGBA8)
	return image
