@tool
extends RefCounted
class_name ProceduralTerrainGeneratorCore
## Deterministic heightfield synthesis. All samples are evaluated in world space.
## The terrain profiles are stylized landform presets, not survey or geological data.

## Padding must cover the diffusion reach (10 cells) plus the thermal reach
## (4 passes) so border samples stay bit-identical across adjacent regions.
const BORDER_PADDING := 16
const CALIBRATION_EXTENT := 4096.0
const CALIBRATION_STEP := 64.0
const THERMAL_EROSION_ITERATIONS := 4
## Weight of the ridged field at ridge_strength 1.0. The meadow default (0.1)
## reproduces the original restrained 0.015 ridge contribution.
const RIDGE_WEIGHT := 0.15
const RIDGE_OCTAVES := 3

## Structural values shared by every terrain type.
const BASE_SETTINGS := {
	"seed": 20261211,
	"width": 256,
	"height": 256,
	"origin_x": 0.0,
	"origin_z": 0.0,
	"vertex_spacing": 1.0,
	"edge_fade_m": 12.0,
	"minimum_area_radius_m": 32.0,
	"flat_placement_x": 0.44,
	"flat_placement_z": 0.50,
	"semi_flat_placement_x": 0.78,
	"semi_flat_placement_z": 0.50,
	"area_transition_width_m": 18.0,
	"area_blend_strength": 1.0,
	"flat_slope_degrees": 0.6,
	"semi_flat_slope_degrees": 3.0,
	"flat_elevation_preference": 0.0,
	"semi_flat_elevation_preference": -0.15,
}

## Landform profiles:
## meadow: low-relief wet grassland, slopes well below the 15 degree walkable limit.
## rolling_hills: temperate downland, broad 20-40 m relief with gentle valleys.
## highlands: upland moors and benches, 40-50 m relief with steeper shoulders.
## mountains: 70-80 m relief, ridged multifractal crests and narrow valleys.
## alpine_ridges: the same relief with sharper, higher-frequency ridgelines.
## plateau_canyon: stepped mesa tops cut by a dominant drainage corridor.
## dunes: low asymmetric sand relief with shallow terracing and almost no drainage.
const TERRAIN_PRESETS := {
	"meadow": {
		"relief_m": 12.0,
		"feature_scale": 180.0,
		"detail_strength": 0.12,
		"valley_strength": 0.8,
		"erosion_strength": 0.9,
		"valley_width": 45.0,
		"domain_warp_strength": 12.0,
		"ridge_strength": 0.1,
		"terrace_strength": 0.0,
		"terrace_step_m": 6.0,
		"talus_angle_degrees": 35.0,
		"flat_area_coverage": 0.26,
		"semi_flat_area_coverage": 0.14,
		"flat_area_count": 1,
		"semi_flat_area_count": 2,
	},
	"rolling_hills": {
		"relief_m": 26.0,
		"feature_scale": 220.0,
		"detail_strength": 0.22,
		"valley_strength": 0.55,
		"erosion_strength": 0.75,
		"valley_width": 55.0,
		"domain_warp_strength": 16.0,
		"ridge_strength": 0.25,
		"terrace_strength": 0.0,
		"terrace_step_m": 6.0,
		"talus_angle_degrees": 34.0,
		"flat_area_coverage": 0.20,
		"semi_flat_area_coverage": 0.10,
		"flat_area_count": 1,
		"semi_flat_area_count": 1,
	},
	"highlands": {
		"relief_m": 42.0,
		"feature_scale": 300.0,
		"detail_strength": 0.28,
		"valley_strength": 0.6,
		"erosion_strength": 0.7,
		"valley_width": 70.0,
		"domain_warp_strength": 22.0,
		"ridge_strength": 0.45,
		"terrace_strength": 0.0,
		"terrace_step_m": 6.0,
		"talus_angle_degrees": 33.0,
		"flat_area_coverage": 0.20,
		"semi_flat_area_coverage": 0.08,
		"flat_area_count": 1,
		"semi_flat_area_count": 1,
	},
	"mountains": {
		"relief_m": 78.0,
		"feature_scale": 420.0,
		"detail_strength": 0.32,
		"valley_strength": 0.5,
		"erosion_strength": 0.55,
		"valley_width": 90.0,
		"domain_warp_strength": 28.0,
		"ridge_strength": 0.8,
		"terrace_strength": 0.0,
		"terrace_step_m": 6.0,
		"talus_angle_degrees": 32.0,
		"flat_area_coverage": 0.20,
		"semi_flat_area_coverage": 0.05,
		"flat_area_count": 1,
		"semi_flat_area_count": 1,
	},
	"alpine_ridges": {
		"relief_m": 80.0,
		"feature_scale": 600.0,
		"detail_strength": 0.25,
		"valley_strength": 0.35,
		"erosion_strength": 0.45,
		"valley_width": 90.0,
		"domain_warp_strength": 34.0,
		"ridge_strength": 1.0,
		"terrace_strength": 0.0,
		"terrace_step_m": 6.0,
		"talus_angle_degrees": 30.0,
		"flat_area_coverage": 0.20,
		"semi_flat_area_coverage": 0.05,
		"flat_area_count": 1,
		"semi_flat_area_count": 1,
	},
	"plateau_canyon": {
		"relief_m": 64.0,
		"feature_scale": 340.0,
		"detail_strength": 0.18,
		"valley_strength": 0.9,
		"erosion_strength": 0.5,
		"valley_width": 80.0,
		"domain_warp_strength": 18.0,
		"ridge_strength": 0.15,
		"terrace_strength": 0.85,
		"terrace_step_m": 8.0,
		"talus_angle_degrees": 40.0,
		"flat_area_coverage": 0.20,
		"semi_flat_area_coverage": 0.06,
		"flat_area_count": 1,
		"semi_flat_area_count": 1,
	},
	"dunes": {
		"relief_m": 18.0,
		"feature_scale": 140.0,
		"detail_strength": 0.08,
		"valley_strength": 0.0,
		"erosion_strength": 0.15,
		"valley_width": 40.0,
		"domain_warp_strength": 8.0,
		"ridge_strength": 0.05,
		"terrace_strength": 0.35,
		"terrace_step_m": 3.0,
		"talus_angle_degrees": 33.0,
		"flat_area_coverage": 0.20,
		"semi_flat_area_coverage": 0.10,
		"flat_area_count": 1,
		"semi_flat_area_count": 1,
	},
}


static func preset_names() -> PackedStringArray:
	return PackedStringArray(TERRAIN_PRESETS.keys())


static func preset_settings(terrain_type: String) -> Dictionary:
	var resolved := terrain_type if TERRAIN_PRESETS.has(terrain_type) else "meadow"
	var settings: Dictionary = BASE_SETTINGS.duplicate(true)
	settings.merge(TERRAIN_PRESETS[resolved].duplicate(true), true)
	settings["terrain_type"] = resolved
	return settings


static func default_settings() -> Dictionary:
	return preset_settings("meadow")


static func generate(settings: Dictionary) -> Dictionary:
	var width := maxi(8, int(settings.get("width", 256)))
	var height := maxi(8, int(settings.get("height", 256)))
	var spacing := maxf(0.125, float(settings.get("vertex_spacing", 1.0)))
	var origin_x := float(settings.get("origin_x", 0.0))
	var origin_z := float(settings.get("origin_z", 0.0))
	var seed_value := int(settings.get("seed", 20261211))
	var relief_m := clampf(float(settings.get("relief_m", 10.0)), 1.0, 80.0)
	var feature_scale := clampf(float(settings.get("feature_scale", 125.0)), 24.0, 2048.0)
	var detail_strength := clampf(float(settings.get("detail_strength", 0.12)), 0.0, 1.0)
	var valley_strength := clampf(float(settings.get("valley_strength", 0.8)), 0.0, 1.0)
	var erosion_strength := clampf(float(settings.get("erosion_strength", 0.9)), 0.0, 1.0)
	var ridge_strength := clampf(float(settings.get("ridge_strength", 0.1)), 0.0, 1.0)
	var terrace_strength := clampf(float(settings.get("terrace_strength", 0.0)), 0.0, 1.0)
	var terrace_step := clampf(float(settings.get("terrace_step_m", 6.0)), 1.0, 24.0)
	var talus_degrees := clampf(float(settings.get("talus_angle_degrees", 35.0)), 15.0, 50.0)
	var terrain_type := String(settings.get("terrain_type", "meadow"))
	var valley_width := clampf(float(settings.get("valley_width", 45.0)), 8.0, 96.0)
	var warp_strength := clampf(float(settings.get("domain_warp_strength", 12.0)), 0.0, 48.0)
	var edge_fade := clampf(float(settings.get("edge_fade_m", 12.0)), 2.0, 64.0)
	var flat_coverage := clampf(float(settings.get("flat_area_coverage", 0.26)), 0.20, 0.40)
	var semi_coverage := clampf(float(settings.get("semi_flat_area_coverage", 0.14)), 0.05, 0.25)
	var flat_count := clampi(int(settings.get("flat_area_count", 1)), 1, 6)
	var semi_count := clampi(int(settings.get("semi_flat_area_count", 2)), 1, 6)
	var minimum_area_radius := clampf(float(settings.get("minimum_area_radius_m", 32.0)), 12.0, 96.0)
	var area_transition := clampf(float(settings.get("area_transition_width_m", 18.0)), 4.0, 64.0)
	var area_blend_strength := clampf(float(settings.get("area_blend_strength", 1.0)), 0.5, 2.0)
	var flat_slope_degrees := clampf(float(settings.get("flat_slope_degrees", 0.6)), 0.0, 2.0)
	var semi_slope_degrees := clampf(float(settings.get("semi_flat_slope_degrees", 3.0)), 2.0, 5.0)
	var flat_elevation := relief_m * 0.15 * clampf(float(settings.get("flat_elevation_preference", 0.0)), -1.0, 1.0)
	var semi_elevation := relief_m * 0.15 * clampf(float(settings.get("semi_flat_elevation_preference", -0.15)), -1.0, 1.0)

	var region_width_m := float(width) * spacing
	var region_height_m := float(height) * spacing
	var flat_areas := _build_area_layout(
		origin_x, origin_z, region_width_m, region_height_m,
		flat_coverage, flat_count, minimum_area_radius, 1.45,
		clampf(float(settings.get("flat_placement_x", 0.44)), 0.08, 0.92),
		clampf(float(settings.get("flat_placement_z", 0.50)), 0.08, 0.92),
		area_transition, seed_value
	)
	var semi_areas := _build_area_layout(
		origin_x, origin_z, region_width_m, region_height_m,
		semi_coverage, semi_count, minimum_area_radius, 1.20,
		clampf(float(settings.get("semi_flat_placement_x", 0.78)), 0.08, 0.92),
		clampf(float(settings.get("semi_flat_placement_z", 0.50)), 0.08, 0.92),
		area_transition, seed_value + 1901
	)

	var noises := _create_noises(seed_value, feature_scale)
	var padded_width := width + BORDER_PADDING * 2
	var padded_height := height + BORDER_PADDING * 2
	var padded_count := padded_width * padded_height
	var macro_field := PackedFloat32Array()
	var raw_field := PackedFloat32Array()
	var valley_field := PackedFloat32Array()
	macro_field.resize(padded_count)
	raw_field.resize(padded_count)
	valley_field.resize(padded_count)

	var phase := float(posmod(seed_value, 10007)) * 0.0017
	for z in range(padded_height):
		var world_z := origin_z + float(z - BORDER_PADDING) * spacing
		for x in range(padded_width):
			var world_x := origin_x + float(x - BORDER_PADDING) * spacing
			var sample := _macro_field_sample(
				Vector2(world_x, world_z), noises, phase, valley_width,
				valley_strength, warp_strength, ridge_strength
			)
			var index := z * padded_width + x
			macro_field[index] = sample["macro"]
			valley_field[index] = sample["valley"]

	# Secondary detail is attenuated on already-steep macro slopes.
	for z in range(1, padded_height - 1):
		for x in range(1, padded_width - 1):
			var index := z * padded_width + x
			var dx := (macro_field[index + 1] - macro_field[index - 1]) / (2.0 * spacing)
			var dz := (
				macro_field[index + padded_width] - macro_field[index - padded_width]
			) / (2.0 * spacing)
			var macro_slope := Vector2(dx, dz).length()
			var detail_mask := 1.0 - clampf(macro_slope / 0.24, 0.0, 1.0) * 0.65
			var world_x := origin_x + float(x - BORDER_PADDING) * spacing
			var world_z := origin_z + float(z - BORDER_PADDING) * spacing
			var warped := _warp_position(Vector2(world_x, world_z), noises, warp_strength)
			var detail := float(noises["detail"].get_noise_2d(warped.x, warped.y))
			raw_field[index] = macro_field[index] + detail * 0.02 * detail_strength * detail_mask

	# A small, stable hillslope-diffusion pass reduces isolated spikes and pits.
	var diffusion := 0.10 + erosion_strength * 0.16
	for _pass in range(10):
		var next_field := raw_field.duplicate()
		for z in range(1, padded_height - 1):
			for x in range(1, padded_width - 1):
				var index := z * padded_width + x
				var average := (
					raw_field[index - 1]
					+ raw_field[index + 1]
					+ raw_field[index - padded_width]
					+ raw_field[index + padded_width]
				) * 0.25
				next_field[index] = lerpf(raw_field[index], average, diffusion)
		raw_field = next_field

	# Thermal (talus) relaxation keeps slopes near the angle of repose of loose
	# material instead of letting diffusion-only ridges exceed it.
	var thermal: Dictionary = _thermal_erosion(
		raw_field, padded_width, padded_height, spacing, talus_degrees
	)
	raw_field = thermal["field"]

	var calibration := _build_global_calibration(noises, seed_value, phase, valley_width,
		valley_strength, warp_strength, detail_strength, ridge_strength)
	var global_low := _percentile(calibration, 0.02)
	var global_high := _percentile(calibration, 0.98)
	var global_mid := (global_low + global_high) * 0.5
	var global_scale := relief_m / maxf(0.001, global_high - global_low)

	var local_values: Array[float] = []
	local_values.resize(width * height)
	for z in range(height):
		for x in range(width):
			var padded_index := (z + BORDER_PADDING) * padded_width + x + BORDER_PADDING
			local_values[z * width + x] = raw_field[padded_index]
	local_values.sort()
	var local_low := _percentile(local_values, 0.02)
	var local_high := _percentile(local_values, 0.98)
	var local_mid := (local_low + local_high) * 0.5
	var local_scale := relief_m / maxf(0.001, local_high - local_low)

	var heights := PackedFloat32Array()
	var valleys_out := PackedFloat32Array()
	heights.resize(width * height)
	valleys_out.resize(width * height)
	var height_map := Image.create_empty(width, height, false, Image.FORMAT_RF)
	var flat_design_mask := PackedByteArray()
	var semi_design_mask := PackedByteArray()
	flat_design_mask.resize(width * height)
	semi_design_mask.resize(width * height)

	for z in range(height):
		for x in range(width):
			var output_index := z * width + x
			var padded_index := (z + BORDER_PADDING) * padded_width + x + BORDER_PADDING
			var raw := float(raw_field[padded_index])
			var global_height := (raw - global_mid) * global_scale
			var local_height := (raw - local_mid) * local_scale
			var edge_distance := minf(
				minf(float(x), float(z)),
				minf(float(width - 1 - x), float(height - 1 - z))
			) * spacing
			var blend := smoothstep(0.0, edge_fade, edge_distance)
			var half_relief := relief_m * 0.5
			var global_final := _terrace(
				half_relief * tanh(global_height / half_relief), terrace_strength, terrace_step
			)
			var local_final := _terrace(
				half_relief * tanh(local_height / half_relief), terrace_strength, terrace_step
			)
			var world_point := Vector2(
				origin_x + float(x) * spacing,
				origin_z + float(z) * spacing
			)
			var semi_weight := _area_set_weight(world_point, semi_areas, area_transition, area_blend_strength)
			var flat_weight := _area_set_weight(world_point, flat_areas, area_transition, area_blend_strength)
			var composed_height := _blend_area_set(
				local_final, world_point, semi_areas, semi_elevation,
				semi_slope_degrees, area_transition, area_blend_strength
			)
			composed_height = _blend_area_set(
				composed_height, world_point, flat_areas, flat_elevation,
				flat_slope_degrees, area_transition, area_blend_strength
			)
			# The shared global field owns the border band. Local landform masks
			# fade out with it, preserving identical samples on adjacent regions.
			var final_height := lerpf(global_final, composed_height, blend)
			heights[output_index] = final_height
			valleys_out[output_index] = valley_field[padded_index]
			if flat_weight >= 0.999 and blend >= 0.999:
				flat_design_mask[output_index] = 1
			if semi_weight >= 0.999 and flat_weight < 0.05 and blend >= 0.999:
				semi_design_mask[output_index] = 1
			height_map.set_pixel(x, z, Color(final_height, 0.0, 0.0, 1.0))

	var surface := _derive_surface_maps(heights, width, height, spacing)
	var soil_blend := PackedFloat32Array()
	soil_blend.resize(width * height)
	for index in range(width * height):
		var slope_factor := clampf(float(surface["slope"][index]) / 0.38, 0.0, 1.0)
		var convexity := clampf(float(surface["curvature"][index]) / 0.025, 0.0, 1.0)
		var wetness := float(valleys_out[index])
		soil_blend[index] = clampf(
			slope_factor * 0.48 + convexity * 0.22 + (1.0 - wetness) * 0.08,
			0.0,
			0.62
		)

	var metrics := _summarize(
		heights, surface, width, height, spacing, flat_design_mask, semi_design_mask
	)
	metrics["calibration_p02"] = global_low
	metrics["calibration_p98"] = global_high
	metrics["local_raw_p02"] = local_low
	metrics["local_raw_p98"] = local_high
	metrics["terrain_type"] = terrain_type
	metrics["thermal_corrected_samples"] = int(thermal["corrected_samples"])
	return {
		"height_map": height_map,
		"heights": heights,
		"slope": surface["slope"],
		"curvature": surface["curvature"],
		"valley_mask": valleys_out,
		"flat_area_mask": flat_design_mask,
		"semi_flat_area_mask": semi_design_mask,
		"soil_blend": soil_blend,
		"metrics": metrics,
		"width": width,
		"height": height,
		"origin_x": origin_x,
		"origin_z": origin_z,
		"vertex_spacing": spacing,
	}


static func _create_noises(seed_value: int, feature_scale: float) -> Dictionary:
	return {
		"broad": _make_noise(seed_value, 1.0 / feature_scale, 2, 0.48),
		"rolling": _make_noise(seed_value + 101, 1.0 / (feature_scale * 0.85), 2, 0.42),
		"ridge": _make_noise(seed_value + 211, 1.0 / (feature_scale * 1.1), 1, 0.5),
		"detail": _make_noise(seed_value + 307, 1.0 / (feature_scale * 0.5), 1, 0.45),
		"warp_x": _make_noise(seed_value + 401, 1.0 / 360.0, 2, 0.5),
		"warp_z": _make_noise(seed_value + 503, 1.0 / 360.0, 2, 0.5),
	}


static func _make_noise(seed_value: int, frequency: float, octaves: int, gain: float) -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = frequency
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = octaves
	noise.fractal_lacunarity = 2.0
	noise.fractal_gain = gain
	return noise


static func _warp_position(point: Vector2, noises: Dictionary, strength: float) -> Vector2:
	if strength <= 0.0001:
		return point
	var warp_x: FastNoiseLite = noises["warp_x"]
	var warp_z: FastNoiseLite = noises["warp_z"]
	return point + Vector2(
		warp_x.get_noise_2d(point.x, point.y),
		warp_z.get_noise_2d(point.x, point.y)
	) * strength


static func _valley_mask(
	world_x: float,
	world_z: float,
	warped: Vector2,
	phase: float,
	width: float,
	noises: Dictionary
) -> float:
	var channel_a := (
		world_x * 0.22
		+ sin(world_x * 0.012 + phase) * 22.0
		+ float(noises["warp_z"].get_noise_2d(warped.x, warped.y)) * 9.0
	)
	var channel_b := (
		world_z * -0.18
		+ sin(world_z * 0.009 + phase * 1.7) * 25.0
		+ float(noises["warp_x"].get_noise_2d(warped.x, warped.y)) * 8.0
	)
	var distance_a := absf(world_z - channel_a)
	var distance_b := absf(world_x - channel_b)
	var mask_a := exp(-pow(distance_a / width, 2.0))
	var mask_b := exp(-pow(distance_b / (width * 0.82), 2.0)) * 0.68
	return maxf(mask_a, mask_b)


static func _macro_field_sample(
	point: Vector2,
	noises: Dictionary,
	phase: float,
	valley_width: float,
	valley_strength: float,
	warp_strength: float,
	ridge_strength: float
) -> Dictionary:
	var warped := _warp_position(point, noises, warp_strength)
	var broad := float(noises["broad"].get_noise_2d(warped.x, warped.y))
	var rolling := float(noises["rolling"].get_noise_2d(warped.x, warped.y))
	var ridge := _ridged_multifractal(warped, noises)
	var valleys := _valley_mask(
		point.x, point.y, warped, phase, valley_width, noises
	)
	var macro := broad * 0.76 + rolling * 0.14 + ridge * ridge_strength * RIDGE_WEIGHT
	macro -= valleys * 0.045 * valley_strength
	return {"macro": macro, "valley": valleys}


## Musgrave-style ridged multifractal: squared ridged octaves with the previous
## octave weighting the next, which produces sharp crests and broad basin floors.
static func _ridged_multifractal(point: Vector2, noises: Dictionary) -> float:
	var ridge_noise: FastNoiseLite = noises["ridge"]
	var total := 0.0
	var weight := 1.0
	var weight_sum := 0.0
	var frequency := 1.0
	var amplitude := 1.0
	for _octave in range(RIDGE_OCTAVES):
		var sample := float(ridge_noise.get_noise_2d(
			point.x * frequency, point.y * frequency
		))
		var ridged := 1.0 - absf(sample)
		ridged *= ridged
		total += ridged * amplitude * weight
		weight_sum += amplitude
		weight = clampf(ridged * 2.0, 0.0, 1.0)
		frequency *= 2.0
		amplitude *= 0.5
	return (total / maxf(0.001, weight_sum)) * 2.0 - 1.0


## Quilez-style smooth terracing: blends toward the nearest bench level, so a
## plateau keeps flat tops and short connecting cliffs instead of hard steps.
static func _terrace(height: float, strength: float, step: float) -> float:
	if strength <= 0.0001 or step <= 0.0001:
		return height
	var bench := roundf(height / step) * step
	return lerpf(height, bench, strength)


## Talus relaxation: move half of every over-steep material excess to the
## downhill neighbors. Mass-conserving per pass; not a hydraulic flow solver.
static func _thermal_erosion(
	field: PackedFloat32Array,
	width: int,
	height: int,
	spacing: float,
	talus_degrees: float
) -> Dictionary:
	var maximum_drop := tan(deg_to_rad(talus_degrees)) * spacing
	var corrected_samples := 0
	if maximum_drop <= 0.0:
		return {"field": field, "corrected_samples": corrected_samples}
	for _iteration in range(THERMAL_EROSION_ITERATIONS):
		var delta := PackedFloat32Array()
		delta.resize(field.size())
		var moved_any := false
		for z in range(1, height - 1):
			for x in range(1, width - 1):
				var index := z * width + x
				var center := float(field[index])
				var neighbor_indices := [
					index - 1, index + 1, index - width, index + width,
				]
				var excess := [0.0, 0.0, 0.0, 0.0]
				var total_excess := 0.0
				for slot in range(4):
					var drop := center - float(field[neighbor_indices[slot]])
					if drop > maximum_drop:
						excess[slot] = drop - maximum_drop
						total_excess += excess[slot]
				if total_excess <= 0.000001:
					continue
				moved_any = true
				corrected_samples += 1
				# Never transport more than the height above the highest neighbor,
				# otherwise a single spike overshoots into a negative pit.
				var highest_neighbor := -INF
				for slot in range(4):
					highest_neighbor = maxf(highest_neighbor, float(field[neighbor_indices[slot]]))
				var moved := minf(total_excess * 0.5, center - highest_neighbor)
				if moved <= 0.000001:
					continue
				delta[index] -= moved
				for slot in range(4):
					if excess[slot] > 0.0:
						delta[neighbor_indices[slot]] += moved * excess[slot] / total_excess
		if not moved_any:
			break
		for index in range(field.size()):
			field[index] += delta[index]
	return {"field": field, "corrected_samples": corrected_samples}


static func _build_global_calibration(
	noises: Dictionary,
	_seed_value: int,
	phase: float,
	valley_width: float,
	valley_strength: float,
	warp_strength: float,
	detail_strength: float,
	ridge_strength: float
) -> Array[float]:
	var samples: Array[float] = []
	var sample_count := int(CALIBRATION_EXTENT / CALIBRATION_STEP) * 2 + 1
	for z in range(sample_count):
		var world_z := -CALIBRATION_EXTENT + float(z) * CALIBRATION_STEP
		for x in range(sample_count):
			var world_x := -CALIBRATION_EXTENT + float(x) * CALIBRATION_STEP
			var point := Vector2(world_x, world_z)
			var sample := _macro_field_sample(
				point, noises, phase, valley_width, valley_strength,
				warp_strength, ridge_strength
			)
			var warped := _warp_position(point, noises, warp_strength)
			var detail := float(noises["detail"].get_noise_2d(warped.x, warped.y))
			var raw: float = sample["macro"]
			raw += detail * 0.02 * detail_strength * 0.8
			samples.append(raw)
	samples.sort()
	return samples


static func _derive_surface_maps(
	heights: PackedFloat32Array,
	width: int,
	height: int,
	spacing: float
) -> Dictionary:
	var slopes := PackedFloat32Array()
	var curvatures := PackedFloat32Array()
	slopes.resize(width * height)
	curvatures.resize(width * height)
	for z in range(height):
		for x in range(width):
			var index := z * width + x
			var left := heights[z * width + maxi(0, x - 1)]
			var right := heights[z * width + mini(width - 1, x + 1)]
			var up := heights[maxi(0, z - 1) * width + x]
			var down := heights[mini(height - 1, z + 1) * width + x]
			var dx := (right - left) / (2.0 * spacing)
			var dz := (down - up) / (2.0 * spacing)
			slopes[index] = atan(Vector2(dx, dz).length())
			var center := heights[index]
			var laplacian := (left + right + up + down - 4.0 * center) / (spacing * spacing)
			curvatures[index] = laplacian
	return {"slope": slopes, "curvature": curvatures}


static func _summarize(
	heights: PackedFloat32Array,
	surface: Dictionary,
	width: int,
	height: int,
	spacing: float,
	flat_design_mask: PackedByteArray,
	semi_design_mask: PackedByteArray
) -> Dictionary:
	var values: Array[float] = []
	var slopes: Array[float] = []
	var flat_area_slopes: Array[float] = []
	var semi_area_slopes: Array[float] = []
	var flat_area_count := 0
	var semi_area_count := 0
	var classified_flat_count := 0
	var classified_semi_count := 0
	var classified_total_count := 0
	var flat_area_max_slope := 0.0
	var semi_area_max_slope := 0.0
	var minimum := INF
	var maximum := -INF
	var pit_count := 0
	var peak_count := 0
	var max_neighbor_delta := 0.0
	for z in range(height):
		for x in range(width):
			var index := z * width + x
			var value := float(heights[index])
			values.append(value)
			minimum = minf(minimum, value)
			maximum = maxf(maximum, value)
			if x > 0:
				max_neighbor_delta = maxf(max_neighbor_delta, absf(value - heights[index - 1]))
			if z > 0:
				max_neighbor_delta = maxf(max_neighbor_delta, absf(value - heights[index - width]))
			var slope_degrees := rad_to_deg(float(surface["slope"][index]))
			if slope_degrees <= 2.0:
				classified_flat_count += 1
			elif slope_degrees <= 5.0:
				classified_semi_count += 1
			if slope_degrees <= 5.0:
				classified_total_count += 1
			if flat_design_mask[index] != 0:
				flat_area_count += 1
				flat_area_slopes.append(slope_degrees)
				flat_area_max_slope = maxf(flat_area_max_slope, slope_degrees)
			if semi_design_mask[index] != 0:
				semi_area_count += 1
				semi_area_slopes.append(slope_degrees)
				semi_area_max_slope = maxf(semi_area_max_slope, slope_degrees)
			if x > 0 and z > 0 and x < width - 1 and z < height - 1:
				slopes.append(slope_degrees)
				var lower_than_all := true
				var higher_than_all := true
				for offset_z in range(-1, 2):
					for offset_x in range(-1, 2):
						if offset_x == 0 and offset_z == 0:
							continue
						var neighbor := heights[(z + offset_z) * width + x + offset_x]
						if value >= neighbor - 0.65:
							lower_than_all = false
						if value <= neighbor + 0.65:
							higher_than_all = false
				if lower_than_all:
					pit_count += 1
				if higher_than_all:
					peak_count += 1
	values.sort()
	slopes.sort()
	flat_area_slopes.sort()
	semi_area_slopes.sort()
	var flat_components := _component_summary(flat_design_mask, width, height, spacing)
	var semi_components := _component_summary(semi_design_mask, width, height, spacing)
	var total_samples := maxi(1, width * height)
	var designed_flat_semi_count := flat_area_count + semi_area_count
	var gentle_count := 0
	for slope in slopes:
		if slope <= 15.0:
			gentle_count += 1
	var sample_count := maxi(1, slopes.size())
	return {
		"minimum_m": minimum,
		"maximum_m": maximum,
		"total_relief_m": maximum - minimum,
		"p02_m": _percentile(values, 0.02),
		"p05_m": _percentile(values, 0.05),
		"p50_m": _percentile(values, 0.50),
		"p95_m": _percentile(values, 0.95),
		"p98_m": _percentile(values, 0.98),
		"slope_p50_degrees": _percentile(slopes, 0.50),
		"slope_p95_degrees": _percentile(slopes, 0.95),
		"fraction_slope_at_most_15_degrees": float(gentle_count) / float(sample_count),
		"flat_area_coverage_ratio": float(flat_area_count) / float(total_samples),
		"semi_flat_area_coverage_ratio": float(semi_area_count) / float(total_samples),
		"designed_flat_semi_coverage_ratio": float(designed_flat_semi_count) / float(total_samples),
		"flat_classification_coverage_ratio": float(classified_flat_count) / float(total_samples),
		"semi_flat_classification_coverage_ratio": float(classified_semi_count) / float(total_samples),
		"flat_semi_classification_coverage_ratio": float(classified_total_count) / float(total_samples),
		"flat_area_max_slope_degrees": flat_area_max_slope,
		"flat_area_p95_slope_degrees": _percentile(flat_area_slopes, 0.95),
		"semi_flat_area_max_slope_degrees": semi_area_max_slope,
		"semi_flat_area_p95_slope_degrees": _percentile(semi_area_slopes, 0.95),
		"flat_area_component_count": flat_components["component_count"],
		"flat_area_largest_component_fraction": flat_components["largest_component_fraction"],
		"flat_area_largest_component_area_m2": flat_components["largest_component_area_m2"],
		"semi_flat_area_component_count": semi_components["component_count"],
		"semi_flat_area_largest_component_fraction": semi_components["largest_component_fraction"],
		"semi_flat_area_largest_component_area_m2": semi_components["largest_component_area_m2"],
		"isolated_pit_count": pit_count,
		"isolated_peak_count": peak_count,
		"max_neighbor_delta_m": max_neighbor_delta,
		"sample_count": width * height,
		"spacing_m": spacing,
	}


static func _build_area_layout(
	origin_x: float,
	origin_z: float,
	region_width_m: float,
	region_height_m: float,
	coverage: float,
	count: int,
	minimum_radius_m: float,
	aspect_ratio: float,
	placement_x: float,
	placement_z: float,
	transition_width_m: float,
	seed_value: int
) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var safe_count := clampi(count, 1, 6)
	var patch_area := region_width_m * region_height_m * coverage / float(safe_count)
	var radius_z := maxf(minimum_radius_m, sqrt(patch_area / (PI * aspect_ratio)))
	var radius_x := radius_z * aspect_ratio
	var maximum_radius_x := region_width_m * 0.42
	var maximum_radius_z := region_height_m * 0.42
	var scale_factor := minf(1.0, minf(maximum_radius_x / radius_x, maximum_radius_z / radius_z))
	radius_x *= scale_factor
	radius_z *= scale_factor
	var inset_x := radius_x + transition_width_m * 0.25
	var inset_z := radius_z + transition_width_m * 0.25
	var min_x := origin_x + inset_x
	var max_x := origin_x + region_width_m - inset_x
	var min_z := origin_z + inset_z
	var max_z := origin_z + region_height_m - inset_z
	for index in range(safe_count):
		var offset := _area_layout_offset(index, safe_count)
		var center_x := origin_x + region_width_m * (placement_x + offset.x)
		var center_z := origin_z + region_height_m * (placement_z + offset.y)
		if min_x <= max_x:
			center_x = clampf(center_x, min_x, max_x)
		else:
			center_x = origin_x + region_width_m * 0.5
		if min_z <= max_z:
			center_z = clampf(center_z, min_z, max_z)
		else:
			center_z = origin_z + region_height_m * 0.5
		var angle := deg_to_rad(float(posmod(seed_value + index * 137, 360)))
		result.append({
			"center": Vector2(center_x, center_z),
			"radius_x": radius_x,
			"radius_z": radius_z,
			"direction": Vector2(cos(angle), sin(angle)),
		})
	return result


static func _area_layout_offset(index: int, count: int) -> Vector2:
	if count == 2:
		return Vector2(0.0, -0.35 if index == 0 else 0.35)
	if count == 3:
		if index == 0:
			return Vector2(-0.18, 0.0)
		if index == 1:
			return Vector2(0.0, 0.0)
		return Vector2(0.18, 0.0)
	if count == 4:
		var offsets := [
			Vector2(-0.14, -0.18),
			Vector2(0.14, -0.18),
			Vector2(-0.14, 0.18),
			Vector2(0.14, 0.18),
		]
		return offsets[index]
	if count > 4:
		var angle := float(index) * 2.399963229728653
		var distance := 0.22 * sqrt(float(index + 1) / float(count))
		return Vector2(cos(angle), sin(angle)) * distance
	return Vector2.ZERO


static func _area_weight(
	point: Vector2,
	area: Dictionary,
	transition_width_m: float,
	blend_strength: float
) -> float:
	var center: Vector2 = area["center"]
	var radius_x := float(area["radius_x"])
	var radius_z := float(area["radius_z"])
	var offset := point - center
	var distance := sqrt(pow(offset.x / radius_x, 2.0) + pow(offset.y / radius_z, 2.0))
	if distance <= 1.0:
		return 1.0
	var transition := transition_width_m / maxf(1.0, minf(radius_x, radius_z))
	if distance >= 1.0 + transition:
		return 0.0
	var weight := 1.0 - smoothstep(1.0, 1.0 + transition, distance)
	return pow(clampf(weight, 0.0, 1.0), blend_strength)


static func _area_set_weight(
	point: Vector2,
	areas: Array[Dictionary],
	transition_width_m: float,
	blend_strength: float
) -> float:
	var result := 0.0
	for area in areas:
		result = maxf(result, _area_weight(point, area, transition_width_m, blend_strength))
	return result


static func _blend_area_set(
	base_height: float,
	point: Vector2,
	areas: Array[Dictionary],
	elevation_m: float,
	slope_degrees: float,
	transition_width_m: float,
	blend_strength: float
) -> float:
	var result := base_height
	var strongest_weight := 0.0
	var target_height := base_height
	for area in areas:
		var weight := _area_weight(point, area, transition_width_m, blend_strength)
		if weight <= strongest_weight:
			continue
		strongest_weight = weight
		var center: Vector2 = area["center"]
		var direction: Vector2 = area["direction"]
		var slope := tan(deg_to_rad(slope_degrees))
		target_height = elevation_m + (point - center).dot(direction) * slope
	return lerpf(result, target_height, strongest_weight)


static func _component_summary(
	mask: PackedByteArray,
	width: int,
	height: int,
	spacing: float
) -> Dictionary:
	var visited := PackedByteArray()
	visited.resize(mask.size())
	var component_count := 0
	var largest_size := 0
	for start_index in range(mask.size()):
		if mask[start_index] == 0 or visited[start_index] != 0:
			continue
		component_count += 1
		var queue := PackedInt32Array()
		queue.push_back(start_index)
		visited[start_index] = 1
		var head := 0
		var component_size := 0
		while head < queue.size():
			var current := queue[head]
			head += 1
			component_size += 1
			var x := current % width
			var z := int(current / width)
			if x > 0:
				_enqueue_component_neighbor(current - 1, mask, visited, queue)
			if x < width - 1:
				_enqueue_component_neighbor(current + 1, mask, visited, queue)
			if z > 0:
				_enqueue_component_neighbor(current - width, mask, visited, queue)
			if z < height - 1:
				_enqueue_component_neighbor(current + width, mask, visited, queue)
		largest_size = maxi(largest_size, component_size)
	var total := maxi(1, width * height)
	return {
		"component_count": component_count,
		"largest_component_samples": largest_size,
		"largest_component_fraction": float(largest_size) / float(total),
		"largest_component_area_m2": float(largest_size) * spacing * spacing,
	}


static func _enqueue_component_neighbor(
	index: int,
	mask: PackedByteArray,
	visited: PackedByteArray,
	queue: PackedInt32Array
) -> void:
	if mask[index] == 0 or visited[index] != 0:
		return
	visited[index] = 1
	queue.push_back(index)


static func _percentile(sorted_values: Array[float], quantile: float) -> float:
	if sorted_values.is_empty():
		return 0.0
	var index := clampi(
		int(round(float(sorted_values.size() - 1) * clampf(quantile, 0.0, 1.0))),
		0,
		sorted_values.size() - 1
	)
	return sorted_values[index]
