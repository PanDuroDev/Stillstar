shader_type spatial;
// The sign of a coming blow around an enemy. A blow that can be struck aside has a whole ring
// that closes onto a second, still one. A blow that must be dodged has four broken blades that
// point inwards. The two differ in shape, so nobody has to tell gold from red.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled, fog_disabled;

#include "effect_tones.gdshaderinc"

// play.x is the time from 0 to 1, play.w is 1 once the answer works, form.x 1 for a dodge.

void vertex() {
	vec3 middle = (VIEW_MATRIX * MODEL_MATRIX[3]).xyz;
	float nearer = 1.0 - min(1.0 / max(length(middle), 0.01), 0.5);
	vec2 corner = VERTEX.xy * length(MODEL_MATRIX[0].xyz);
	POSITION = PROJECTION_MATRIX * vec4((middle + vec3(corner, 0.0)) * nearer, 1.0);
}

void fragment() {
	vec2 at = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y * 2.0);
	float d = length(at);
	float radius = mix(0.92, 0.5, play.x);
	float inside = -1.0;
	if (form.x < 0.5) {
		float ring = mix(0.045, 0.062, play.w) - abs(d - radius);
		float goal = 0.026 - abs(d - 0.5);
		inside = max(ring, goal * step(0.0, play.x));
	} else {
		float turn = atan(at.y, at.x) + PI * 0.25 + (1.0 - play.x) * 0.9;
		float quarter = (fract(turn / (PI * 0.5)) - 0.5) * PI * 0.5;
		vec2 blade = vec2(d * cos(quarter), d * sin(quarter));
		float arc = min(0.05 - abs(d - radius), (0.52 - abs(quarter)) * d);
		// The point of each blade shows where the danger closes in.
		float point = (0.2 - abs(blade.y) * 1.5 - (radius - blade.x)) * 0.6;
		inside = max(arc, min(point, blade.x < radius ? 1.0 : -1.0));
	}
	vec4 paint = effect_paint(inside, 0.016, mix(1.0, 0.036, play.w), 0.0);
	ALBEDO = paint.rgb;
	ALPHA = paint.a * mix(0.8, 1.0, play.w) * smoothstep(0.0, 0.12, play.x + play.w);
	if (ALPHA < 0.01) {
		discard;
	}
}
