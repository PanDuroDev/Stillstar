shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
// Anime water with real depth. The bed is seen through the water, bent by ripples and
// absorbed with distance; drifting lines and foam lie on the surface. From below, the
// surface shows a bright window to the sky.

#include "water_pattern.gdshaderinc"

uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform vec3 shallow_color : source_color = vec3(0.36, 0.82, 0.85);
uniform vec3 deep_color : source_color = vec3(0.05, 0.33, 0.62);
uniform vec3 sky_color : source_color = vec3(0.66, 0.88, 0.98);
uniform vec3 foam_color : source_color = vec3(0.97, 1.0, 1.0);
// Share of red, green, and blue light lost per metre of water.
uniform vec3 absorption = vec3(0.42, 0.13, 0.09);
uniform float depth_range = 6.0;
// Rivers move their pattern along UV.y; still water uses world coordinates.
uniform bool flows_along_uv = false;
uniform float flow_speed = 0.25;
uniform float pattern_scale = 0.55;
// Waterfall feet: world x, y, z, and drop height.
uniform vec4 waterfalls[8];
uniform int waterfall_count = 0;

varying vec3 v_world;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec3 world_behind(vec2 uv, mat4 inverse_projection, mat4 inverse_view) {
	float raw_depth = max(texture(depth_texture, uv).r, 0.000001);
	vec4 view_position = inverse_projection * vec4(uv * 2.0 - 1.0, raw_depth, 1.0);
	return (inverse_view * vec4(view_position.xyz / view_position.w, 1.0)).xyz;
}

void fragment() {
	float distance_to_camera = length(VERTEX);
	vec2 surface = flows_along_uv ? vec2(UV.x, UV.y * 0.55 - TIME * flow_speed) : v_world.xz + TIME * flow_speed;
	surface += vec2(sin(surface.y * 0.9 + TIME * 0.5), cos(surface.x * 0.8 - TIME * 0.4)) * 0.35;
	float border = cell_border(surface * pattern_scale, TIME);
	// Lines come and go in patches, like light on real ripples.
	float patches = sin(surface.x * 0.13 + TIME * 0.2) * sin(surface.y * 0.17 - TIME * 0.15) * 0.5 + 0.5;
	float near = 1.0 - smoothstep(50.0, 180.0, distance_to_camera);
	float lines = (1.0 - smoothstep(0.0, 0.035, border)) * near * smoothstep(0.25, 0.8, patches);
	vec2 ripple = vec2(sin(surface.x * 2.3 + surface.y * 1.1 + TIME * 1.6), cos(surface.y * 2.7 - surface.x * 0.8 + TIME * 1.3));
	float facing = clamp(abs(dot(normalize(VIEW), normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz))), 0.0, 1.0);

	vec3 bed = world_behind(SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX);
	vec2 bent_uv = SCREEN_UV + ripple * 0.012 / (1.0 + distance_to_camera * 0.06);

	if (CAMERA_POSITION_WORLD.y < v_world.y) {
		// Steep views leave the water; flat ones mirror the deep.
		float window = smoothstep(0.45, 0.72, facing + ripple.x * 0.05);
		vec3 above = mix(texture(screen_texture, bent_uv + ripple * 0.01).rgb, sky_color, 0.35);
		vec3 color = mix(mix(deep_color, shallow_color, 0.45), above, window);
		ALBEDO = mix(color, foam_color, (1.0 - smoothstep(0.0, 0.12, border)) * near * 0.55);
		ALPHA = 1.0;
	} else {
		float depth = max(v_world.y - bed.y, 0.0);
		vec3 bent_bed = world_behind(bent_uv, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX);
		// Things in front of the water must not bleed into it.
		if (bent_bed.y > v_world.y || depth < 0.15) {
			bent_uv = SCREEN_UV;
			bent_bed = bed;
		}
		float bent_depth = max(v_world.y - bent_bed.y, 0.0);
		float path = min(distance(bent_bed, v_world), bent_depth * 3.0 + 0.2);
		vec3 clear = exp(-absorption * path);
		float deep = smoothstep(0.0, depth_range, bent_depth);
		vec3 behind = texture(screen_texture, bent_uv).rgb;
		behind += behind * caustics(bent_bed, TIME) * near * smoothstep(0.1, 0.6, bent_depth) * 0.45;
		vec3 color = mix(mix(shallow_color, deep_color, deep), behind, clear * 0.85);
		color = mix(color, sky_color, pow(1.0 - facing, 4.0) * 0.6);
		color = mix(color, foam_color, lines * mix(0.34, 0.14, deep));

		float ring = cell_border(v_world.xz * 0.7, TIME * 2.0);
		float wobble = sin(TIME * 1.3 + v_world.x * 0.7) * sin(TIME * 0.9 + v_world.z * 0.6);
		float foam = 1.0 - smoothstep(0.16, 0.24, depth + wobble * 0.05 - (1.0 - smoothstep(0.0, 0.3, border)) * 0.12);
		for (int i = 0; i < waterfall_count; i++) {
			float reach = length(v_world - waterfalls[i].xyz) / (6.0 + waterfalls[i].w * 0.18);
			foam = max(foam, 1.0 - smoothstep(0.0, 0.1, reach + ring * 1.1 - 0.75));
		}
		ALBEDO = mix(color, foam_color, foam * 0.9);
		ALPHA = smoothstep(0.0, 0.05, depth);
	}
}
