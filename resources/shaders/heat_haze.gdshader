shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_test_disabled, depth_draw_never, fog_disabled;
// Hot air that lets the far desert swim. Only things some way off move, and only low ones.

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform float strength : hint_range(0.0, 1.0) = 0.0;

void vertex() {
	POSITION = vec4(VERTEX.xy * 2.0, 1.0, 1.0);
}

float distance_at(vec2 uv, mat4 inverse_projection) {
	vec4 seen = inverse_projection * vec4(uv * 2.0 - 1.0, max(texture(depth_texture, uv).r, 0.000001), 1.0);
	return -seen.z / seen.w;
}

void fragment() {
	vec3 ray = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz) * -1.0;
	float far = smoothstep(25.0, 130.0, distance_at(SCREEN_UV, INV_PROJECTION_MATRIX));
	float low = exp(-abs(ray.y) * 14.0);
	float share = far * low * strength;
	if (share < 0.02) {
		discard;
	}
	float bearing = atan(ray.x, ray.z);
	vec2 wave = vec2(
		sin(ray.y * 260.0 - TIME * 5.0 + sin(bearing * 60.0 + TIME) * 2.0),
		sin(ray.y * 170.0 - TIME * 3.7 + bearing * 90.0)
	);
	vec2 uv = SCREEN_UV + wave * vec2(0.0016, 0.0011) * share;
	// Nothing that stands near may smear into the far view.
	uv = distance_at(uv, INV_PROJECTION_MATRIX) > 25.0 ? uv : SCREEN_UV;
	ALBEDO = mix(texture(screen_texture, uv).rgb, vec3(0.98, 0.86, 0.66), 0.1 * share);
	ALPHA = 1.0;
}
