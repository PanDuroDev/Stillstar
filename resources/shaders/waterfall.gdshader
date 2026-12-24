shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_opaque;
// The solid body of a waterfall behind the river surface. UV.x is in metres around it, UV2.x
// the height above the pool, and UV2.y the seconds since the lip.

#include "falling_water.gdshaderinc"

global uniform vec4 sky_tint;

varying float v_side_light;

void vertex() {
	VERTEX += NORMAL * (fall_lump(UV.x, UV2.y, TIME) - 0.5) * 0.4;
	v_side_light = dot(normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz), normalize(vec3(-0.4, 0.5, 0.6)));
}

void fragment() {
	float streaks = fall_streaks(UV.x, UV2.y, TIME);
	ALBEDO = mix(fall_color(streaks + v_side_light * 0.14), fall_foam_color, fall_breakup(UV2.x, streaks)) * sky_tint.rgb;
	// Under the surface it scatters into a plume of bubbles.
	float bubbles = value_noise(vec2(UV.x * 2.6, UV2.x * 2.6 + TIME * 2.2));
	ALPHA = step(-UV2.x * 0.75, bubbles);
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
