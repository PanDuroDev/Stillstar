extends SceneTree

const Core = preload("res://addons/procedural_terrain_generator/procedural_terrain_generator_core.gd")

var _assertions := 0
var _failures := 0


func _initialize() -> void:
	_test_determinism_and_seed_variation()
	_test_numeric_health_and_relief()
	_test_slope_distribution_and_local_extrema()
	_test_flat_and_semi_flat_composition()
	_test_world_space_border_continuity()
	_test_terrain_presets()
	_test_terracing()
	_test_thermal_erosion()
	_test_editor_dock_minimum_size()
	print(
		"Procedural Terrain Generator tests: %d assertions, %d failures."
		% [_assertions, _failures]
	)
	quit(0 if _failures == 0 else 1)


func _expect(condition: bool, description: String) -> void:
	_assertions += 1
	if condition:
		return
	_failures += 1
	printerr("FAIL: " + description)


func _test_determinism_and_seed_variation() -> void:
	var settings := Core.default_settings()
	var first: Dictionary = Core.generate(settings)
	var second: Dictionary = Core.generate(settings)
	var first_heights: PackedFloat32Array = first["heights"]
	var second_heights: PackedFloat32Array = second["heights"]
	var identical := first_heights.size() == second_heights.size()
	for index in [0, 4096, 16384, 32768, 49152, 65535]:
		identical = identical and is_equal_approx(first_heights[index], second_heights[index])
	_expect(identical, "Identical seed/settings must reproduce identical samples.")

	var changed_settings := settings.duplicate()
	changed_settings["seed"] = int(settings["seed"]) + 1
	var changed: Dictionary = Core.generate(changed_settings)
	var changed_heights: PackedFloat32Array = changed["heights"]
	var different := false
	for index in [0, 4096, 16384, 32768, 49152, 65535]:
		if not is_equal_approx(first_heights[index], changed_heights[index]):
			different = true
			break
	_expect(different, "A different seed must produce different height samples.")


func _test_numeric_health_and_relief() -> void:
	var result: Dictionary = Core.generate(Core.default_settings())
	var heights: PackedFloat32Array = result["heights"]
	var finite := true
	for sample in heights:
		if is_nan(sample) or is_inf(sample):
			finite = false
			break
	_expect(finite, "All generated height samples must be finite.")

	var metrics: Dictionary = result["metrics"]
	var relief := float(metrics["total_relief_m"])
	_expect(relief >= 8.0 and relief <= 12.0,
		"Default meadow relief must remain between 8 m and 12 m. Got %.3f m." % relief)
	_expect(float(metrics["p95_m"]) > float(metrics["p05_m"]),
		"Elevation percentiles must report a non-flat distribution.")
	_expect(float(metrics["calibration_p98"]) > float(metrics["calibration_p02"]),
		"Global world-space calibration must have a valid range.")


func _test_slope_distribution_and_local_extrema() -> void:
	var result: Dictionary = Core.generate(Core.default_settings())
	var metrics: Dictionary = result["metrics"]
	_expect(float(metrics["slope_p95_degrees"]) <= 12.0,
		"Meadow p95 slope should be <=12 degrees. Got %.2f." % float(metrics["slope_p95_degrees"]))
	_expect(float(metrics["fraction_slope_at_most_15_degrees"]) >= 0.90,
		"At least 90 percent of the meadow should be <=15 degrees.")
	_expect(int(metrics["isolated_pit_count"]) <= 2,
		"Unintended isolated pits should be rare. Found %d." % int(metrics["isolated_pit_count"]))
	_expect(int(metrics["isolated_peak_count"]) <= 2,
		"Unintended isolated peaks should be rare. Found %d." % int(metrics["isolated_peak_count"]))
	_expect(float(metrics["max_neighbor_delta_m"]) <= 1.25,
		"Neighboring samples should not form abrupt height jumps.")


func _test_flat_and_semi_flat_composition() -> void:
	var result: Dictionary = Core.generate(Core.default_settings())
	var metrics: Dictionary = result["metrics"]
	var flat_coverage := float(metrics["flat_area_coverage_ratio"])
	var semi_coverage := float(metrics["semi_flat_area_coverage_ratio"])
	var combined_coverage := float(metrics["designed_flat_semi_coverage_ratio"])
	_expect(flat_coverage >= 0.20 and flat_coverage <= 0.30,
		"One broad connected near-flat plain should cover 20-30 percent. Got %.1f%%." % (flat_coverage * 100.0))
	_expect(semi_coverage >= 0.08 and semi_coverage <= 0.18,
		"Additional semi-flat areas should cover at least 8 percent. Got %.1f%%." % (semi_coverage * 100.0))
	_expect(combined_coverage >= 0.30 and combined_coverage <= 0.45,
		"Designed flat and semi-flat areas should cover 30-45 percent. Got %.1f%%." % (combined_coverage * 100.0))
	_expect(float(metrics["flat_area_largest_component_fraction"]) >= 0.20,
		"The main near-flat plain must be one connected component of at least 20 percent of the region.")
	_expect(float(metrics["semi_flat_area_largest_component_fraction"]) >= 0.04,
		"At least one semi-flat area must remain a spacious connected component.")
	_expect(float(metrics["flat_area_max_slope_degrees"]) <= 2.0,
		"The designated near-flat plain must remain within its 2-degree slope tolerance.")
	_expect(float(metrics["semi_flat_area_p95_slope_degrees"]) >= 2.0
		and float(metrics["semi_flat_area_p95_slope_degrees"]) <= 5.0,
		"The designated semi-flat areas must remain within the 2-5 degree target range.")
	_expect(float(metrics["semi_flat_area_max_slope_degrees"]) <= 5.0,
		"The maximum slope inside designated semi-flat cores must not exceed 5 degrees.")
	_expect(int(metrics["flat_area_component_count"]) >= 1,
		"The near-flat area component detector must report the main plain.")
	_expect(int(metrics["semi_flat_area_component_count"]) >= 1,
		"The semi-flat area component detector must report its open areas.")


func _test_world_space_border_continuity() -> void:
	var base_settings := Core.default_settings()
	var left: Dictionary = Core.generate(base_settings)
	var overlapping_settings := base_settings.duplicate()
	overlapping_settings["origin_x"] = 255.0
	var overlapping: Dictionary = Core.generate(overlapping_settings)
	var left_heights: PackedFloat32Array = left["heights"]
	var overlapping_heights: PackedFloat32Array = overlapping["heights"]
	var continuous := true
	for z in range(0, 256, 7):
		var left_edge := left_heights[z * 256 + 255]
		var same_world_sample := overlapping_heights[z * 256]
		if not is_equal_approx(left_edge, same_world_sample):
			continuous = false
			break
	_expect(continuous,
		"The same global coordinate must yield the same border sample in adjacent region builds.")


func _test_terrain_presets() -> void:
	var names := Core.preset_names()
	_expect(names.size() >= 7, "At least seven terrain presets must be available.")
	var meadow: Dictionary = Core.generate(Core.preset_settings("meadow"))
	for terrain_name in names:
		var settings := Core.preset_settings(terrain_name)
		_expect(
			String(settings["terrain_type"]) == terrain_name,
			"Preset %s must report its own terrain type." % terrain_name
		)
		var first: Dictionary = Core.generate(settings)
		var heights: PackedFloat32Array = first["heights"]
		var finite := true
		for sample in heights:
			if is_nan(sample) or is_inf(sample):
				finite = false
				break
		_expect(finite, "Preset %s must produce finite height samples." % terrain_name)
		var relief := float(first["metrics"]["total_relief_m"])
		_expect(
			relief >= float(settings["relief_m"]) * 0.5
			and relief <= float(settings["relief_m"]) * 1.2,
			"Preset %s should honor its %.1f m relief target. Got %.2f m."
			% [terrain_name, float(settings["relief_m"]), relief]
		)
		var second: Dictionary = Core.generate(settings)
		var second_heights: PackedFloat32Array = second["heights"]
		_expect(
			is_equal_approx(heights[4096], second_heights[4096])
			and is_equal_approx(heights[49152], second_heights[49152]),
			"Preset %s must stay deterministic." % terrain_name
		)
	var mountains: Dictionary = Core.generate(Core.preset_settings("mountains"))
	_expect(
		float(mountains["metrics"]["slope_p95_degrees"])
		> float(meadow["metrics"]["slope_p95_degrees"]) + 5.0,
		"Mountain slopes should be clearly steeper than the meadow."
	)


func _test_terracing() -> void:
	var terraced_settings := Core.preset_settings("plateau_canyon")
	var terraced: Dictionary = Core.generate(terraced_settings)
	var relaxed_settings := terraced_settings.duplicate()
	relaxed_settings["terrace_strength"] = 0.0
	var relaxed: Dictionary = Core.generate(relaxed_settings)
	var terraced_gentle := float(
		terraced["metrics"]["fraction_slope_at_most_15_degrees"]
	)
	var relaxed_gentle := float(
		relaxed["metrics"]["fraction_slope_at_most_15_degrees"]
	)
	_expect(
		terraced_gentle >= relaxed_gentle,
		"Terracing must not reduce the share of gentle samples."
	)
	var step := float(terraced_settings["terrace_step_m"])
	var terraced_distance := _mean_bench_distance(terraced["heights"], step)
	var relaxed_distance := _mean_bench_distance(relaxed["heights"], step)
	_expect(
		terraced_distance < relaxed_distance * 0.5,
		"Terracing must move most samples toward the nearest bench level (%.3f vs %.3f)."
		% [terraced_distance, relaxed_distance]
	)


func _mean_bench_distance(heights: PackedFloat32Array, step: float) -> float:
	var total := 0.0
	for sample in heights:
		total += absf(sample / step - roundf(sample / step))
	return total / float(heights.size())


func _test_thermal_erosion() -> void:
	var meadow: Dictionary = Core.generate(Core.default_settings())
	_expect(
		int(meadow["metrics"]["thermal_corrected_samples"]) == 0,
		"The gentle meadow must stay below the default angle of repose."
	)
	var field := PackedFloat32Array()
	field.resize(64)
	field[27] = 6.0
	var mass_before := 0.0
	for sample in field:
		mass_before += sample
	var relaxed: Dictionary = Core._thermal_erosion(field, 8, 8, 1.0, 20.0)
	_expect(
		int(relaxed["corrected_samples"]) > 0,
		"A loose spike above the angle of repose must be relaxed."
	)
	var relaxed_field: PackedFloat32Array = relaxed["field"]
	var mass_after := 0.0
	var peak_after := 0.0
	for sample in relaxed_field:
		mass_after += sample
		peak_after = maxf(peak_after, sample)
	_expect(
		absf(mass_after - mass_before) < 0.01,
		"Talus relaxation must conserve material."
	)
	_expect(peak_after < 6.0, "Talus relaxation must lower the over-steep peak.")


func _test_editor_dock_minimum_size() -> void:
	var dock: Control = load(
		"res://addons/procedural_terrain_generator/procedural_terrain_dock.gd"
	).new()
	root.add_child(dock)
	var minimum_size := dock.get_combined_minimum_size()
	_expect(
		minimum_size.y <= 600.0,
		"The editor dock must scroll instead of stretching the editor to %d px."
		% int(minimum_size.y)
	)
	dock.free()
