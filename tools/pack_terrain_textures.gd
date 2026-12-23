extends SceneTree
## Packs the Poly Haven terrain maps cached by tools/fetch_free_assets.py into
## the channel layout Terrain3D expects, repainted in a flat anime palette:
##   <id>_albedo_height.png  RGB albedo, A height (displacement)
##   <id>_normal_rough.png   RGB OpenGL normal, A roughness
## Run: godot --headless --path . --script res://tools/pack_terrain_textures.gd

const CACHE_ROOT := "res://.asset_cache/terrain"
const OUTPUT_ROOT := "res://assets/terrain"
## Layer name (a Poly Haven id, unless listed in SOURCES) -> dark, middle, and light paint colours.
const PALETTES := {
	"rocky_terrain_02": [Color("5f9a4c"), Color("74ac55"), Color("8cbd60")],
	"forest_ground_04": [Color("ae875b"), Color("bd9768"), Color("ccab7d")],
	"rock_face_03": [Color("808aa0"), Color("949cae"), Color("a8afbc")],
	"painted_snow": [Color("c6d4e8"), Color("d2ddee"), Color("dfe8f4")],
	"painted_sand": [Color("e0bd84"), Color("ecd09a"), Color("f6e2b4")],
	"painted_red_rock": [Color("b86f52"), Color("c67e5c"), Color("d38f6b")],
}
## Layers painted from another layer's photograph.
const SOURCES := {
	"painted_snow": "rocky_terrain_02",
	"painted_sand": "rocky_terrain_02",
	"painted_red_rock": "rock_face_03",
}
## Layers in the same brush strokes as the rock models, so cliffs and boulders match.
const BRUSHED: Array[String] = ["rock_face_03", "painted_red_rock"]
const BRUSH_TEXTURE := "res://assets/models/textures/rock.png"
## Photographic detail is blurred down to this many pixels before painting.
const PAINT_RESOLUTION := 112
const NORMAL_STRENGTH := 0.35
const ROUGHNESS := 0.95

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
	for texture_id: String in PALETTES:
		if not _pack(texture_id):
			failed = true
	quit(1 if failed else 0)


func _pack(texture_id: String) -> bool:
	var source_id: String = SOURCES.get(texture_id, texture_id)
	var source := CACHE_ROOT.path_join(source_id).path_join(source_id)
	var albedo := _load(source + "_diffuse.jpg")
	var height := _load(source + "_displacement.png")
	var normal := _load(source + "_nor_gl.jpg")
	if albedo == null or height == null or normal == null:
		return false

	var size := albedo.get_size()
	for image in [height, normal]:
		if image.get_size() != size:
			image.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)

	var is_brushed := texture_id in BRUSHED
	var tones := _brush_tones(size) if is_brushed else _paint_tones(albedo)
	if tones.is_empty():
		return false
	var palette: Array = PALETTES[texture_id]
	var albedo_height := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	var normal_rough := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	for y in range(size.y):
		for x in range(size.x):
			var tone := tones[y * size.x + x]
			var color: Color = (
				(palette[0] as Color).lerp(palette[1], tone * 2.0) if tone < 0.5
				else (palette[1] as Color).lerp(palette[2], tone * 2.0 - 1.0)
			)
			# Neighbouring layers meet along the strokes instead of along photographed grit.
			color.a = lerpf(0.25, 0.75, tone) if is_brushed else height.get_pixel(x, y).r
			albedo_height.set_pixel(x, y, color)
			var packed_normal := Color(0.5, 0.5, 1.0).lerp(
				normal.get_pixel(x, y), NORMAL_STRENGTH * (0.5 if is_brushed else 1.0)
			)
			packed_normal.a = ROUGHNESS
			normal_rough.set_pixel(x, y, packed_normal)

	var output := OUTPUT_ROOT.path_join(texture_id)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output))
	for pair in [[albedo_height, "_albedo_height.png"], [normal_rough, "_normal_rough.png"]]:
		var path: String = output.path_join(texture_id + pair[1])
		var error: Error = (pair[0] as Image).save_png(path)
		if error != OK:
			push_error("Could not save %s: %s" % [path, error_string(error)])
			return false
		# Keep an existing import file: scenes refer to its UID.
		if not FileAccess.file_exists(path + ".import"):
			var import_file := FileAccess.open(path + ".import", FileAccess.WRITE)
			import_file.store_string(IMPORT_TEMPLATE)
			import_file.close()
		print("Packed ", path)
	return true


## Blurs the photo into brush-sized blobs and gathers them into soft tone steps.
func _paint_tones(albedo: Image) -> PackedFloat32Array:
	var painted := albedo.duplicate() as Image
	painted.resize(PAINT_RESOLUTION, PAINT_RESOLUTION, Image.INTERPOLATE_LANCZOS)
	painted.resize(albedo.get_width(), albedo.get_height(), Image.INTERPOLATE_CUBIC)
	var tones := PackedFloat32Array()
	var mean := 0.0
	var square := 0.0
	for y in range(painted.get_height()):
		for x in range(painted.get_width()):
			var value := painted.get_pixel(x, y).get_luminance()
			tones.append(value)
			mean += value
			square += value * value
	mean /= tones.size()
	var deviation := sqrt(maxf(square / tones.size() - mean * mean, 0.000001))
	for index in range(tones.size()):
		var tone := clampf(0.5 + (tones[index] - mean) / (deviation * 4.0), 0.0, 1.0)
		var step := tone * 3.0
		tones[index] = (floorf(step) + smoothstep(0.3, 0.7, step - floorf(step))) / 3.0
	return tones


func _brush_tones(size: Vector2i) -> PackedFloat32Array:
	var tones := PackedFloat32Array()
	var brush := _load(BRUSH_TEXTURE)
	if brush != null:
		brush.resize(size.x, size.y, Image.INTERPOLATE_CUBIC)
		for y in range(size.y):
			for x in range(size.x):
				tones.append(clampf(0.5 + (brush.get_pixel(x, y).r - 0.5) * 2.6, 0.0, 1.0))
	return tones


func _load(path: String) -> Image:
	var image := Image.load_from_file(ProjectSettings.globalize_path(path))
	if image == null or image.is_empty():
		push_error("Missing terrain source map %s. Run tools/fetch_free_assets.py first." % path)
		return null
	if image.is_compressed():
		image.decompress()
	image.convert(Image.FORMAT_RGBA8)
	return image
