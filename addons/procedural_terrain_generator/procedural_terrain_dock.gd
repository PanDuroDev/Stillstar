@tool
extends VBoxContainer

const Core = preload("res://addons/procedural_terrain_generator/procedural_terrain_generator_core.gd")
const PERCENT_KEYS := [
	"flat_area_coverage",
	"semi_flat_area_coverage",
	"flat_placement_x",
	"flat_placement_z",
	"semi_flat_placement_x",
	"semi_flat_placement_z",
]
const INTEGER_KEYS := [
	"seed",
	"width",
	"height",
	"flat_area_count",
	"semi_flat_area_count",
]

var _content: VBoxContainer
var _spins: Dictionary = {}
var _terrain_type: OptionButton
var _region_id: LineEdit
var _status: Label
var _last_preview: Dictionary = {}
var _preview_settings: Dictionary = {}


func _ready() -> void:
	custom_minimum_size = Vector2(260.0, 180.0)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	# The dock content is taller than any practical editor window, so it must
	# scroll; otherwise its minimum height stretches the whole editor layout.
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(scroll)
	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_content)

	_content.add_child(_make_heading("Procedural Terrain Generator"))
	_content.add_child(_make_label(
		"Preview first. Generation writes only to an empty Terrain3D data directory."
	))
	_terrain_type = OptionButton.new()
	for terrain_name in Core.preset_names():
		_terrain_type.add_item(terrain_name)
	_terrain_type.tooltip_text = "Landform profile applied to the numeric controls below."
	_content.add_child(_make_label("Terrain type"))
	_content.add_child(_terrain_type)
	var apply_preset_button := Button.new()
	apply_preset_button.text = "Apply Terrain Preset"
	apply_preset_button.pressed.connect(_on_apply_preset)
	_content.add_child(apply_preset_button)

	_add_spin("seed", "Seed", 0.0, 2147483647.0, 1.0)
	_add_spin("width", "Region width (vertices)", 64.0, 2048.0, 64.0)
	_add_spin("height", "Region height (vertices)", 64.0, 2048.0, 64.0)
	_add_spin("vertex_spacing", "Vertex spacing (m)", 0.125, 8.0, 0.125)
	_add_spin("relief_m", "Target relief (m)", 1.0, 80.0, 0.5)
	_add_spin("feature_scale", "Broad feature scale (m)", 24.0, 2048.0, 1.0)
	_add_spin("detail_strength", "Detail strength", 0.0, 1.0, 0.05)
	_add_spin("ridge_strength", "Ridge strength", 0.0, 1.0, 0.05)
	_add_spin("valley_strength", "Valley strength", 0.0, 1.0, 0.05)
	_add_spin("valley_width", "Valley width (m)", 8.0, 96.0, 1.0)
	_add_spin("domain_warp_strength", "Domain warp (m)", 0.0, 48.0, 1.0)
	_add_spin("erosion_strength", "Slope relaxation", 0.0, 1.0, 0.05)
	_add_spin("terrace_strength", "Terrace strength", 0.0, 1.0, 0.05)
	_add_spin("terrace_step_m", "Terrace step (m)", 1.0, 24.0, 0.5)
	_add_spin("talus_angle_degrees", "Talus angle (degrees)", 15.0, 50.0, 1.0)
	_add_spin("origin_x", "World origin X (m)", -4096.0, 4096.0, 1.0)
	_add_spin("origin_z", "World origin Z (m)", -4096.0, 4096.0, 1.0)
	_content.add_child(_make_heading("Flat and Semi-flat Landform Composition"))
	_add_spin("flat_area_coverage", "Near-flat target coverage (%)", 20.0, 40.0, 1.0)
	_add_spin("semi_flat_area_coverage", "Semi-flat target coverage (%)", 5.0, 25.0, 1.0)
	_add_spin("flat_area_count", "Near-flat area count", 1.0, 6.0, 1.0)
	_add_spin("semi_flat_area_count", "Semi-flat area count", 1.0, 6.0, 1.0)
	_add_spin("minimum_area_radius_m", "Minimum area radius (m)", 12.0, 96.0, 1.0)
	_add_spin("area_transition_width_m", "Area edge transition width (m)", 4.0, 64.0, 1.0)
	_add_spin("area_blend_strength", "Area blend strength", 0.5, 2.0, 0.05)
	_add_spin("flat_slope_degrees", "Near-flat target slope (max 2°)", 0.0, 2.0, 0.1)
	_add_spin("semi_flat_slope_degrees", "Semi-flat target slope (2–5°)", 2.0, 5.0, 0.1)
	_add_spin("flat_elevation_preference", "Near-flat elevation preference (-1 to +1)", -1.0, 1.0, 0.05)
	_add_spin("semi_flat_elevation_preference", "Semi-flat elevation preference (-1 to +1)", -1.0, 1.0, 0.05)
	_add_spin("flat_placement_x", "Near-flat placement X (%)", 8.0, 92.0, 1.0)
	_add_spin("flat_placement_z", "Near-flat placement Z (%)", 8.0, 92.0, 1.0)
	_add_spin("semi_flat_placement_x", "Semi-flat placement X (%)", 8.0, 92.0, 1.0)
	_add_spin("semi_flat_placement_z", "Semi-flat placement Z (%)", 8.0, 92.0, 1.0)
	_region_id = LineEdit.new()
	_region_id.placeholder_text = "region_id"
	_region_id.text = "new_meadow"
	_content.add_child(_make_label("Output region ID"))
	_content.add_child(_region_id)
	var preview_button := Button.new()
	preview_button.text = "Preview Numerical Result"
	preview_button.pressed.connect(_preview)
	_content.add_child(preview_button)
	var generate_button := Button.new()
	generate_button.text = "Generate into Empty Terrain3D Data"
	generate_button.pressed.connect(_generate_into_open_region)
	_content.add_child(generate_button)
	_status = _make_label("No preview generated.")
	_content.add_child(_status)


func _make_heading(value: String) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", 16)
	return label


func _make_label(value: String) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _add_spin(
	key: String, label_text: String, minimum: float, maximum: float, step: float
) -> SpinBox:
	_content.add_child(_make_label(label_text))
	var spin := SpinBox.new()
	spin.min_value = minimum
	spin.max_value = maximum
	spin.step = step
	spin.value = _display_value(key, Core.default_settings())
	spin.allow_greater = false
	spin.allow_lesser = false
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_child(spin)
	_spins[key] = spin
	return spin


func _display_value(key: String, settings: Dictionary) -> float:
	var value := float(settings.get(key, 0.0))
	if PERCENT_KEYS.has(key):
		return value * 100.0
	return value


func _current_terrain_type() -> String:
	if _terrain_type.selected < 0:
		return "meadow"
	return _terrain_type.get_item_text(_terrain_type.selected)


func _on_apply_preset() -> void:
	var preset: Dictionary = Core.preset_settings(_current_terrain_type())
	for key in _spins:
		_spins[key].value = _display_value(key, preset)
	_status.text = "Applied the %s terrain preset. Run the preview to validate it." % preset["terrain_type"]


func _settings() -> Dictionary:
	var settings := Core.preset_settings(_current_terrain_type())
	for key in _spins:
		settings[key] = _spins[key].value
	for key in PERCENT_KEYS:
		settings[key] = float(_spins[key].value) / 100.0
	for key in INTEGER_KEYS:
		settings[key] = int(_spins[key].value)
	settings["terrain_type"] = _current_terrain_type()
	return settings


func _preview() -> void:
	_preview_settings = _settings().duplicate(true)
	_last_preview = Core.generate(_preview_settings)
	var metrics: Dictionary = _last_preview["metrics"]
	_status.text = (
		"Preview (%s): %.2f m relief | p95 %.1f° | <=15° %.1f%% | flat %.1f%% | semi-flat %.1f%% | largest plain %.1f%% | %d pits / %d peaks | %d talus corrections"
		% [
			metrics["terrain_type"],
			metrics["total_relief_m"],
			metrics["slope_p95_degrees"],
			float(metrics["fraction_slope_at_most_15_degrees"]) * 100.0,
			float(metrics["flat_area_coverage_ratio"]) * 100.0,
			float(metrics["semi_flat_area_coverage_ratio"]) * 100.0,
			float(metrics["flat_area_largest_component_fraction"]) * 100.0,
			metrics["isolated_pit_count"],
			metrics["isolated_peak_count"],
			metrics["thermal_corrected_samples"],
		]
	)


func _generate_into_open_region() -> void:
	if _last_preview.is_empty():
		_status.text = "Run a numerical preview before generating."
		return
	if _settings() != _preview_settings:
		_status.text = "Settings changed after preview. Run the preview again before generating."
		return
	if not _valid_region_id(_region_id.text):
		_status.text = "Region ID must use lowercase snake_case."
		return
	var scene_root := EditorInterface.get_edited_scene_root()
	if scene_root == null:
		_status.text = "Open a region scene containing a Terrain3D node first."
		return
	var terrain := scene_root.find_child("Terrain3D", true, false)
	if terrain == null or not terrain.is_class("Terrain3D"):
		_status.text = "The edited scene does not contain a Terrain3D node."
		return

	var width := int(_preview_settings["width"])
	var height := int(_preview_settings["height"])
	var spacing := float(_preview_settings["vertex_spacing"])
	if width != height:
		_status.text = "Terrain3D regions must be square. Set equal width and height."
		return
	if not [64, 128, 256, 512, 1024, 2048].has(width):
		_status.text = "Terrain3D region size must be 64, 128, 256, 512, 1024, or 2048."
		return

	var origin_x := float(_preview_settings["origin_x"])
	var origin_z := float(_preview_settings["origin_z"])
	var region_extent := float(width) * spacing
	var origin_aligned := (
		is_equal_approx(origin_x, roundf(origin_x / region_extent) * region_extent)
		and is_equal_approx(origin_z, roundf(origin_z / region_extent) * region_extent)
	)
	if not origin_aligned:
		_status.text = "World origin must align to the Terrain3D region grid."
		return

	var data: Object = terrain.get("data") as Object
	if data == null or int(data.call("get_region_count")) > 0:
		_status.text = "Refusing to replace loaded terrain data. Use a new empty region."
		return
	var assets: Object = terrain.get("assets") as Object
	if assets == null or int(assets.call("get_texture_count")) < 2:
		_status.text = "The Terrain3D scene needs grass and soil texture assets at IDs 0 and 1."
		return

	var output_directory := "res://resources/terrain/%s/data" % _region_id.text
	var absolute_directory := ProjectSettings.globalize_path(output_directory)
	if DirAccess.dir_exists_absolute(absolute_directory):
		var existing := DirAccess.open(output_directory)
		if existing == null or not existing.get_files().is_empty() or not existing.get_directories().is_empty():
			_status.text = "Output directory already contains data. Nothing was changed."
			return
	else:
		var directory_error: Error = DirAccess.make_dir_recursive_absolute(absolute_directory)
		if directory_error != OK:
			_status.text = "Could not create the output directory: " + error_string(directory_error)
			return

	var maps: Dictionary = _last_preview
	var origin := Vector3(origin_x, 0.0, origin_z)
	terrain.set("region_size", width)
	terrain.set("vertex_spacing", spacing)
	terrain.set("data_directory", output_directory)
	data.call(
		"import_images",
		[maps["height_map"], null, null],
		origin,
		0.0,
		1.0
	)
	var soil: PackedFloat32Array = maps["soil_blend"]
	for z in range(height):
		for x in range(width):
			var position := Vector3(
				origin.x + float(x) * spacing,
				0.0,
				origin.z + float(z) * spacing
			)
			data.call("set_control_base_id", position, 0)
			data.call("set_control_overlay_id", position, 1)
			data.call("set_control_blend", position, soil[z * width + x])
			data.call("set_control_auto", position, false)
	data.call(
		"update_maps",
		ClassDB.class_get_integer_constant("Terrain3DRegion", "TYPE_CONTROL"),
		true,
		false
	)
	data.call("calc_height_range", true)
	data.call("save_directory", output_directory)

	var saved_directory := DirAccess.open(output_directory)
	if saved_directory == null or saved_directory.get_files().is_empty():
		_status.text = "Terrain3D did not persist region resources. Check the editor output."
		return
	_status.text = "Generated %dx%d at %.3f m spacing. Save the edited region scene to persist its resource path." % [
		width, height, spacing
	]


func _valid_region_id(value: String) -> bool:
	var expression := RegEx.new()
	expression.compile("^[a-z][a-z0-9]*(?:_[a-z0-9]+)*$")
	return expression.search(value) != null
