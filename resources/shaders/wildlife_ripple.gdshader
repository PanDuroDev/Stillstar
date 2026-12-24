shader_type spatial;
// Rings and a small wake round something that swims. The sheet lies on the water with the
// swimmer at a point ahead of its middle, facing -Z.
render_mode unshaded, shadows_disabled, depth_draw_never, cull_disabled;

#include "falling_water.gdshaderinc"

uniform vec3 foam_color : source_color = vec3(0.97, 1.0, 1.0);

varying vec4 v_pose;
varying vec2 v_place;

void vertex() {
	// Its phase, how hard it splashes, and how fast it swims.
	v_pose = INSTANCE_CUSTOM;
	v_place = VERTEX.xz;
}

void fragment() {
	vec2 from = v_place * vec2(1.0, v_place.y > 0.0 ? mix(1.0, 0.55, v_pose.z) : 1.15);
	float away = length(from * vec2(1.35, 1.0));
	float wobble = sin(atan(from.y, from.x) * 5.0 + TIME * 1.4 + v_pose.x * 9.0) * 0.012;
	// A thin line where the body meets the water, and rings that run out and fade.
	float line = 1.0 - smoothstep(0.012, 0.024, abs(away - 0.185 + wobble));
	float ring_at = fract(TIME * 0.45 + v_pose.x);
	float ring = 1.0 - smoothstep(0.010, 0.022, abs(away - 0.19 - ring_at * 0.42 + wobble));
	ring *= (1.0 - ring_at) * (0.35 + 0.5 * v_pose.z);
	float torn = value_noise(from * 9.0 + vec2(v_pose.x * 7.0, -TIME * 3.0)) * 0.6
		+ value_noise(from * 21.0 + vec2(3.0, -TIME * 5.0)) * 0.4;
	float splash = v_pose.y * smoothstep(0.0, 0.06, torn - mix(0.42, 0.85, smoothstep(0.15, 0.65, away)));
	ALBEDO = foam_color;
	ALPHA = clamp(max(max(line * 0.75, ring), splash), 0.0, 1.0);
}
