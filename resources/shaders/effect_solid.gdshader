shader_type spatial;
// Small solid things made of light: bolts, darts, and empty cases.
render_mode unshaded, shadows_disabled;

#include "effect_tones.gdshaderinc"

void fragment() {
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	vec3 paint = mix(tone_dark.rgb, tone_base.rgb, step(0.24, facing));
	ALBEDO = mix(paint, tone_core.rgb, step(0.62, facing));
}
