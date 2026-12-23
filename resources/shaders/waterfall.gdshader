shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_opaque;
// The body of a waterfall behind the river surface: a solid core inside a torn veil.
// UV is in metres around and down the column; UV2.y runs from 0 at the lip to 1 at
// the foot. COLOR.r is 0 on the core and 1 on the veil.

#include "falling_water.gdshaderinc"

varying float v_side_light;

void vertex() {
	// Lumps of water travel down with the fall.
	float lump = value_noise(vec2(UV.x * 0.6 + COLOR.r * 17.0, UV.y * 0.22 - TIME * fall_speed * 0.22));
	VERTEX += NORMAL * (lump - 0.5) * (0.3 + COLOR.r * 0.9) * smoothstep(0.02, 0.25, UV2.y);
	v_side_light = dot(normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz), normalize(vec3(-0.4, 0.5, 0.6)));
}

void fragment() {
	float layer = COLOR.r;
	float streaks = fall_streaks(UV + vec2(layer * 31.0, 0.0), TIME);
	ALBEDO = mix(fall_color(streaks + v_side_light * 0.14), fall_foam_color, layer * 0.3);
	// The veil opens into strands and is densest where the water breaks up.
	ALPHA = mix(1.0, step(0.66 - 0.1 * UV2.y, streaks) * step(0.12, UV2.y), step(0.5, layer));
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
