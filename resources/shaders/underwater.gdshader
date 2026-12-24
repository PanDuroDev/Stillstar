shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_test_disabled, depth_draw_never, fog_disabled;
// Full-screen water in front of a submerged camera: haze that thickens with distance,
// light on the bed, and a waterline where the surface crosses the screen.

#include "water_pattern.gdshaderinc"

global uniform vec4 sky_tint;
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec3 bright_color : source_color = vec3(0.28, 0.74, 0.84);
uniform vec3 deep_color : source_color = vec3(0.03, 0.25, 0.50);
uniform vec3 light_color : source_color = vec3(0.85, 1.0, 0.95);
uniform float haze_density = 0.075;
uniform float water_level = 0.0;

void vertex() {
	POSITION = vec4(VERTEX.xy * 2.0, 1.0, 1.0);
}

void fragment() {
	vec2 ndc = SCREEN_UV * 2.0 - 1.0;
	vec4 lens = INV_PROJECTION_MATRIX * vec4(ndc, 1.0, 1.0);
	vec3 lens_world = (INV_VIEW_MATRIX * vec4(lens.xyz / lens.w, 1.0)).xyz;
	float raw_depth = max(texture(depth_texture, SCREEN_UV).r, 0.000001);
	vec4 seen = INV_PROJECTION_MATRIX * vec4(ndc, raw_depth, 1.0);
	vec3 seen_world = (INV_VIEW_MATRIX * vec4(seen.xyz / seen.w, 1.0)).xyz;

	// The lens is only centimetres tall, so its waterline moves by less than a millimetre.
	float below = water_level + (1.0 + sin(ndc.x * 6.0 + TIME * 2.0)) * 0.0004 - lens_world.y;
	if (below < 0.0) {
		discard;
	}
	vec3 ray = seen_world - CAMERA_POSITION_WORLD;
	float reach = length(ray);
	ray /= reach;
	bool hits_surface = ray.y > 0.0 && seen_world.y > water_level;
	if (hits_surface) {
		reach = max(water_level - CAMERA_POSITION_WORLD.y, 0.0) / max(ray.y, 0.001);
	}
	float haze = max(1.0 - exp(-reach * haze_density), 0.2);
	// Slanted shafts of light drift through the haze above the horizon.
	float shafts = sin(ray.x * 9.0 + ray.y * 4.0 + TIME * 0.3) * sin(ray.z * 11.0 - TIME * 0.23);
	float sunk = clamp((water_level - CAMERA_POSITION_WORLD.y) * 0.06, 0.0, 0.6);
	float upward = smoothstep(-0.7, 0.7, ray.y);
	vec3 color = mix(deep_color, bright_color, clamp(upward + shafts * 0.12 * upward - sunk, 0.0, 1.0));

	float light = hits_surface ? 0.0 : caustics(seen_world, TIME) * 0.3 * (1.0 - haze);
	float line = 1.0 - smoothstep(0.0, 0.0012, below);
	light = max(light, line * 0.6);
	float cover = 1.0 - (1.0 - haze) * (1.0 - light);
	ALBEDO = (color * haze * (1.0 - light) + light_color * light) / cover * sky_tint.rgb;
	ALPHA = cover;
}
