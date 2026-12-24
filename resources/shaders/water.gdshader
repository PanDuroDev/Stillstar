shader_type spatial;
// Writing depth lets the upper of two joined surfaces, such as a river in a lake, win.
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_always;
// Anime water with real depth. The bed is seen through the water, bent by ripples and
// absorbed with distance; drifting lines and foam lie on the surface. From below, the
// surface shows a bright window to the sky.

#include "water_pattern.gdshaderinc"
#include "falling_water.gdshaderinc"
#include "climate.gdshaderinc"

uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform vec3 shallow_color : source_color = vec3(0.36, 0.82, 0.85);
uniform vec3 deep_color : source_color = vec3(0.05, 0.33, 0.62);
uniform vec3 foam_color : source_color = vec3(0.97, 1.0, 1.0);
// Share of red, green, and blue light lost per metre of water.
uniform vec3 absorption = vec3(0.42, 0.13, 0.09);
uniform float depth_range = 5.0;
// Rivers move their pattern along UV.y; still water uses world coordinates.
uniform bool flows_along_uv = false;
uniform float flow_speed = 0.25;
uniform float pattern_scale = 0.55;
// Waterfall feet: world x, y, z, and drop height.
uniform vec4 waterfalls[8];
uniform vec2 waterfall_directions[8];
uniform int waterfall_count = 0;

// The swimmer's position at the surface, with the strength of the ripples in w.
global uniform vec4 water_swimmer;

varying vec3 v_world;

void vertex() {
	if (flows_along_uv) {
		VERTEX += NORMAL * fall_lump(UV.x, UV2.y, TIME) * 0.35 * smoothstep(0.6, 1.0, COLOR.r);
	}
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec3 world_behind(vec2 uv, mat4 inverse_projection, mat4 inverse_view) {
	float raw_depth = max(texture(depth_texture, uv).r, 0.000001);
	vec4 view_position = inverse_projection * vec4(uv * 2.0 - 1.0, raw_depth, 1.0);
	return (inverse_view * vec4(view_position.xyz / view_position.w, 1.0)).xyz;
}

// Foam where falls strike the water: a white boil, then broken waves that roll away from it.
// It uses world positions, so rivers and lakes that overlap draw the same.
float fall_foam(vec2 place, float level) {
	float foam = 0.0;
	for (int i = 0; i < waterfall_count; i++) {
		vec2 from = place - waterfalls[i].xz;
		float size = 1.0 + waterfalls[i].w * 0.025;
		if (dot(from, from) > 900.0 || abs(level - waterfalls[i].y) > 0.6) {
			continue;
		}
		vec2 ahead = waterfall_directions[i];
		float along = dot(from, ahead);
		float across = max(abs(dot(from, vec2(-ahead.y, ahead.x))) - 6.0, 0.0);
		float away = length(vec2(across, max(along, -along * 0.6))) / size;
		float ragged = value_noise(place * 0.9 - ahead * TIME * 1.3) * 0.65
			+ value_noise(place * 2.3 - ahead * TIME * 2.1 + 31.0) * 0.35;
		float boil = 1.0 - smoothstep(0.0, 0.25, away - 0.9 - ragged * 2.6);
		// Waves thin out and break apart as they roll.
		float wave = sin(away * 2.3 - TIME * 2.6 + ragged * 3.2);
		float fading = smoothstep(1.0, 9.0, away);
		float rolling = smoothstep(0.0, 0.12, wave - mix(0.25, 1.02, fading))
			* smoothstep(0.0, 0.1, ragged - mix(0.22, 0.6, fading));
		foam = max(foam, max(boil, rolling * 0.85));
	}
	return foam;
}

void fragment() {
	// The hour's light on the water's own colours.
	vec3 shallow_lit = shallow_color * sky_tint.rgb;
	vec3 deep_lit = deep_color * sky_tint.rgb;
	vec3 foam_lit = foam_color * sky_tint.rgb;
	vec3 fall_foam_lit = fall_foam_color * sky_tint.rgb;
	vec3 fall_water_lit = fall_water_color * sky_tint.rgb;
	vec3 sky_color = sky_mirror.rgb;
	// Streaks stay as wide as the fall where the river narrows towards it.
	float falling = flows_along_uv ? COLOR.r * (1.0 - smoothstep(7.8, 8.8, abs(UV.x))) : 0.0;
	// Grows over the last metres of level water and is full at the lip.
	float lip = smoothstep(0.0, 0.45, falling);
	// Ripple lines fade out where a river and a lake meet, so no border shows.
	float joined = flows_along_uv ? COLOR.g : 1.0 - smoothstep(0.5, 0.75, UV2.x);
	float distance_to_camera = length(VERTEX);
	// Rivers draw their pattern out along the current; it runs slower beside the banks.
	float current = 1.0 - 0.35 * smoothstep(2.0, 8.0, abs(UV.x));
	vec2 surface = flows_along_uv ? vec2(UV.x * 0.9, UV.y * 0.26 - TIME * flow_speed * 0.75) : v_world.xz + TIME * flow_speed;
	surface += vec2(sin(surface.y * 0.9 + TIME * 0.5), cos(surface.x * 0.8 - TIME * 0.4)) * 0.35;
	float border = cell_border(surface * pattern_scale, TIME);
	// Lines come and go in patches, like light on real ripples.
	float patches = sin(surface.x * 0.13 + TIME * 0.2) * sin(surface.y * 0.17 - TIME * 0.15) * 0.5 + 0.5;
	// Only pieces of the net show, so it reads as glints and not as cracks.
	patches *= smoothstep(0.42, 0.72, value_noise(surface * vec2(1.3, 0.9) + TIME * 0.12));
	float near = 1.0 - smoothstep(50.0, 180.0, distance_to_camera);
	float lines = (1.0 - smoothstep(0.0, 0.07, border)) * current * near * smoothstep(0.25, 0.8, patches) * joined * (1.0 - lip);
	vec2 ripple = vec2(
		sin(v_world.x * 2.3 + v_world.z * 1.1 + TIME * 1.6), cos(v_world.z * 2.7 - v_world.x * 0.8 + TIME * 1.3)
	);
	float facing = clamp(abs(dot(normalize(VIEW), normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz))), 0.0, 1.0);

	// Rings spread from the swimmer.
	vec2 from_swimmer = v_world.xz - water_swimmer.xz;
	float swimmer_distance = length(from_swimmer);
	float ring = 0.0;
	if (swimmer_distance < 5.0 && abs(v_world.y - water_swimmer.y) < 0.5) {
		float wave = sin(swimmer_distance * 7.0 - TIME * 6.0 + ripple.x * 0.4);
		ring = wave * water_swimmer.w * smoothstep(3.2, 0.5, swimmer_distance);
		ripple += from_swimmer / max(swimmer_distance, 0.1) * ring * 2.5;
	}

	// Raindrops draw rings close by, on water that lies level.
	float drops = 0.0;
	if (weather_now.x > 0.01 && distance_to_camera < 45.0 && falling < 0.1) {
		drops = rain_rings(v_world.xz, TIME, weather_now.x) * smoothstep(45.0, 18.0, distance_to_camera);
	}

	vec3 bed = world_behind(SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX);
	vec3 water;
	float cover = 1.0;

	if (CAMERA_POSITION_WORLD.y < v_world.y && falling < 0.4) {
		// Steep views leave the water; flat ones mirror the deep.
		float window = smoothstep(0.45, 0.72, facing + ripple.x * 0.05);
		vec2 bent_uv = SCREEN_UV + ripple * 0.012 / (1.0 + distance_to_camera * 0.06);
		vec3 above = mix(texture(screen_texture, bent_uv).rgb, sky_color, 0.35);
		water = mix(mix(deep_lit, shallow_lit, 0.45), above, window);
		water = mix(water, foam_lit, (1.0 - smoothstep(0.0, 0.12, border)) * near * 0.4);
		water = mix(water, fall_foam_lit, fall_foam(v_world.xz, v_world.y) * 0.75);
	} else {
		float depth = max(v_world.y - bed.y, 0.0);
		// Past the lip there is no bed, only the valley far below, which is not deep water.
		// Flat views look out over it from further upstream; no river bed lies deeper than this.
		float open = flows_along_uv ? smoothstep(-9.0, -6.0, UV2.y) * step(UV2.y, -0.0001) : 0.0;
		open *= smoothstep(2.6, 3.0, depth);
		depth = mix(mix(depth, 2.0, open), min(depth, 1.1), lip);
		float seen_distance = distance(bed, CAMERA_POSITION_WORLD);
		// Water bends and scatters the view more the deeper it is, which also softens shadows
		// on the bed. Samples on another object, such as a swimmer in front of the bed, are
		// rejected by their distance; otherwise a second copy of it would appear beside it.
		vec2 bend = ripple * 0.016 * clamp(depth, 0.0, 1.0) / (1.0 + distance_to_camera * 0.06);
		vec2 aspect = vec2(VIEWPORT_SIZE.y / VIEWPORT_SIZE.x, 1.0);
		float spread = clamp(depth * 0.35, 0.0, 1.0) * 0.022 / (1.0 + distance_to_camera * 0.12);
		vec3 behind = texture(screen_texture, SCREEN_UV).rgb * 0.001;
		float weight = 0.001;
		for (int i = 0; i < 6; i++) {
			float angle = float(i) * 2.4 + border;
			vec2 uv = SCREEN_UV + (bend + vec2(cos(angle), sin(angle)) * spread * sqrt(float(i) / 5.0)) * aspect;
			vec3 found = world_behind(uv, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX);
			float same = 1.0 - smoothstep(0.35, 0.6, abs(distance(found, CAMERA_POSITION_WORLD) - seen_distance) - depth * 0.15);
			same *= step(found.y, v_world.y);
			behind += texture(screen_texture, uv).rgb * same;
			weight += same;
		}
		behind /= weight;

		float path = min(distance(bed, v_world), depth * 3.0) + 0.3 * smoothstep(0.0, 0.3, depth);
		vec3 clear = exp(-absorption * path);
		float deep = smoothstep(0.0, depth_range, depth);
		float light = smoothstep(0.35, 0.75, value_noise(bed.xz * 0.6 - TIME * 0.15));
		behind += behind * caustics(bed, TIME) * light * near * smoothstep(0.1, 0.6, depth) * 0.3;
		// Light scattered by the water itself lifts everything in it, shadows included.
		vec3 body = mix(mix(shallow_lit, deep_lit, deep), fall_water_lit, lip * 0.45);
		water = mix(body, behind, clear * mix(0.9, 0.72, smoothstep(0.0, 1.5, depth)) * (1.0 - max(lip * 0.9, open)));
		water = mix(water, sky_color, pow(1.0 - facing, 4.0) * 0.6);
		water = mix(water, foam_lit, drops * 0.4);
		water = mix(water, foam_lit, lines * mix(0.2, 0.08, deep));

		// Wide foam belongs on beaches; a body standing in the water only gets a thin line.
		vec3 slope = cross(dFdx(bed), dFdy(bed));
		float beach = smoothstep(0.25, 0.6, abs(slope.y) / max(length(slope), 0.000001));
		// The wash along a shore is soft and broken: it swells, thins out, and leaves gaps.
		vec2 drift = vec2(TIME * 0.11, -TIME * 0.08);
		float grain = value_noise(v_world.xz * 1.7 + drift * 2.0) * 0.6 + value_noise(v_world.xz * 4.3 - drift * 3.0) * 0.4;
		float reach = mix(0.35, 1.0, value_noise(v_world.xz * 0.23 + drift)) * (0.85 + 0.15 * sin(TIME * 1.1 + v_world.x * 0.35 + v_world.z * 0.27));
		float wash = 1.0 - smoothstep(0.02, mix(0.07, 0.17, beach) * reach, depth + (grain - 0.35) * 0.09);
		float foam = wash * mix(0.45, 0.8, beach) * smoothstep(0.2, 0.5, reach);
		foam = max(foam, smoothstep(0.6, 0.8, ring - (1.0 - smoothstep(0.0, 0.25, border)) * 0.4) * 0.35);
		water = mix(water, foam_lit, foam * 0.9);
		// The same white as the foot of the fall, so the two run into each other.
		water = mix(water, fall_foam_lit, fall_foam(v_world.xz, v_world.y));
		cover = smoothstep(0.0, 0.09, depth);
	}

	if (falling > 0.0) {
		// Level water draws out into a few long threads, foams where it bends over the lip, and
		// takes on the colours of the fall little by little below it.
		float streaks = fall_streaks(UV.x, UV2.y, TIME);
		float sheet = smoothstep(0.46, 0.86, falling);
		float threads = smoothstep(0.0, 0.1, streaks - mix(0.86, 0.62, smoothstep(0.1, 0.6, falling)));
		float bend = smoothstep(0.75, 0.0, abs(UV2.y - 0.3));
		float churn = value_noise(vec2(UV.x * 0.9, (UV2.y - TIME) * 2.2)) * 0.6
			+ value_noise(vec2(UV.x * 2.6 + 19.0, (UV2.y - TIME) * 4.0)) * 0.4;
		float crest = smoothstep(0.0, 0.1, churn - mix(1.0, 0.56, bend));
		// Broken water along both banks hides where the ribbon leaves them.
		float at_bank = smoothstep(0.1, 0.45, falling) * (1.0 - sheet);
		float past_bank = abs(UV.x) - 6.7 + churn * 0.9;
		float bank = smoothstep(0.0, 0.1, past_bank + 0.45) * at_bank;
		water = mix(water, fall_color(streaks + 0.06) * sky_tint.rgb, sheet);
		water = mix(water, fall_foam_lit, max(max(threads * smoothstep(0.04, 0.4, falling) * 0.85, crest * 0.9), bank));
		water = mix(water, fall_foam_lit, fall_breakup(UV2.x, streaks) * step(0.5, falling));
		cover = mix(cover, 1.0, smoothstep(0.5, 0.8, falling)) * (1.0 - smoothstep(0.0, 0.1, past_bank) * at_bank);
		// Below the pool only wisps remain.
		cover *= smoothstep(-0.5, -0.05, UV2.x);
	}
	ALBEDO = water;
	ALPHA = cover;
}
