shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
// Anime water for lakes and rivers: a depth gradient, drifting cell lines,
// and white foam along shores and below waterfalls.

uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec3 shallow_color : source_color = vec3(0.42, 0.85, 0.86);
uniform vec3 deep_color : source_color = vec3(0.09, 0.42, 0.72);
uniform vec3 sky_color : source_color = vec3(0.66, 0.88, 0.98);
uniform vec3 foam_color : source_color = vec3(0.97, 1.0, 1.0);
uniform float depth_range = 5.0;
// Rivers move their pattern along UV.y; still water uses world coordinates.
uniform bool flows_along_uv = false;
uniform float flow_speed = 0.25;
uniform float pattern_scale = 0.55;
// Waterfall feet: world x, y, z, and drop height.
uniform vec4 waterfalls[8];
uniform int waterfall_count = 0;

varying vec3 v_world;

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

// Distance to the border between wobbling cells.
float cell_border(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	float nearest = 8.0;
	float second = 8.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 offset = vec2(float(x), float(y));
			vec2 point = 0.5 + 0.42 * sin(TIME * 0.7 + 6.2831 * hash22(cell + offset));
			float d = length(offset + point - f);
			if (d < nearest) {
				second = nearest;
				nearest = d;
			} else {
				second = min(second, d);
			}
		}
	}
	return second - nearest;
}

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float raw_depth = texture(depth_texture, SCREEN_UV).r;
	vec4 view_position = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw_depth, 1.0);
	vec3 bed = (INV_VIEW_MATRIX * vec4(view_position.xyz / view_position.w, 1.0)).xyz;
	float depth = max(v_world.y - bed.y, 0.0);
	float distance_to_camera = length(VERTEX);

	vec2 surface = flows_along_uv ? vec2(UV.x, UV.y * 0.22 - TIME * flow_speed) : v_world.xz + TIME * flow_speed;
	surface += vec2(sin(surface.y * 0.9 + TIME * 0.5), cos(surface.x * 0.8 - TIME * 0.4)) * 0.35;
	float border = cell_border(surface * pattern_scale);
	// Lines come and go in patches, like light on real ripples.
	float patches = sin(surface.x * 0.13 + TIME * 0.2) * sin(surface.y * 0.17 - TIME * 0.15) * 0.5 + 0.5;
	float near = 1.0 - smoothstep(50.0, 180.0, distance_to_camera);
	float lines = (1.0 - smoothstep(0.0, 0.05, border)) * near * smoothstep(0.25, 0.8, patches);

	float facing = clamp(dot(normalize(VIEW), normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz)), 0.0, 1.0);
	float deep = smoothstep(0.0, depth_range, depth);
	vec3 color = mix(shallow_color, deep_color, deep);
	color = mix(color, sky_color, pow(1.0 - facing, 4.0) * 0.6);
	color = mix(color, foam_color, lines * mix(0.38, 0.14, deep));

	float wobble = sin(TIME * 1.3 + v_world.x * 0.7) * sin(TIME * 0.9 + v_world.z * 0.6);
	float foam = 1.0 - smoothstep(0.16, 0.24, depth + wobble * 0.05 - (1.0 - smoothstep(0.0, 0.3, border)) * 0.12);
	for (int i = 0; i < waterfall_count; i++) {
		float reach = length(v_world - waterfalls[i].xyz) / (6.0 + waterfalls[i].w * 0.18);
		foam = max(foam, 1.0 - smoothstep(0.0, 0.12, reach - 0.35 - border * 0.8));
	}
	color = mix(color, foam_color, foam * 0.9);

	ALBEDO = color;
	ALPHA = clamp(max(smoothstep(0.0, 0.05, depth) * mix(0.55, 0.96, smoothstep(0.0, 2.5, depth)), foam * smoothstep(0.0, 0.04, depth)), 0.0, 1.0);
}
