shader_type spatial;
render_mode specular_disabled;
// A frozen lake: pale plates, white cracks, drifted snow, and a glint of sky.

#include "water_pattern.gdshaderinc"

global uniform vec4 sky_mirror;

uniform vec3 deep_color : source_color = vec3(0.42, 0.68, 0.86);
uniform vec3 ice_color : source_color = vec3(0.68, 0.87, 0.96);
uniform vec3 crack_color : source_color = vec3(0.93, 0.98, 1.0);

varying vec3 v_world;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = v_world.xz + vec2(sin(v_world.z * 0.31), cos(v_world.x * 0.27)) * 1.2;
	// A fixed time keeps the plates still.
	float plates = cell_border(p * 0.11, 3.0);
	float splinters = cell_border(p * 0.42 + 7.0, 5.0);
	float near = 1.0 - smoothstep(40.0, 160.0, length(VERTEX));
	float crack = max(1.0 - smoothstep(0.01, 0.035, plates), (1.0 - smoothstep(0.0, 0.03, splinters)) * 0.45 * near);
	float tone = sin(p.x * 0.09) * sin(p.y * 0.07 + 1.0) * 0.5 + 0.5;
	float drift = smoothstep(0.55, 0.8, sin(p.x * 0.13 + p.y * 0.05) * sin(p.y * 0.17 - p.x * 0.04) - splinters * 0.3);
	vec3 color = mix(mix(deep_color, ice_color, tone), crack_color, max(crack, drift * 0.6));
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	ALBEDO = mix(color, sky_mirror.rgb, pow(1.0 - facing, 4.0) * 0.6);
	ROUGHNESS = 1.0;
}
