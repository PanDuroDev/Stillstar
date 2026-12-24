shader_type spatial;
// Drawn smoke and flames: lumpy discs with a lit and a shaded side that are eaten from within.
// A flame runs from its core through its body into its dark smoke.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled;

#include "effect_tones.gdshaderinc"
#include "effect_flight.gdshaderinc"

global uniform vec4 sky_tint;

// form.x is the size of a puff, form.y the share shown. play.w is 0 for a flame that gives its
// own light, 1 for smoke in the light of the hour.

varying float v_life;
varying flat vec3 v_chances;

void vertex() {
	float id = UV2.x;
	v_chances = flight_chances(id);
	v_life = clamp(play.x / mix(0.6, 1.0, v_chances.z), 0.0, 1.0);
	float time = play.x * flight_pace.w;
	vec3 place = flight_place(flight_direction(v_chances), mix(0.3, 1.0, fract(v_chances.z * 7.3)), time);
	float size = form.x * mix(0.6, 1.2, v_chances.x) * mix(0.45, 1.0, 1.0 - pow(1.0 - v_life, 3.0));
	size *= step(id, form.y) * step(v_life, 0.999);
	float turn = (v_chances.y - 0.5) * (3.0 + v_life);
	vec2 corner = mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn))) * VERTEX.xy * size;
	VERTEX = place + INV_VIEW_MATRIX[0].xyz * corner.x + INV_VIEW_MATRIX[1].xyz * corner.y;
}

void fragment() {
	vec2 at = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y * 2.0);
	float turn = atan(at.y, at.x);
	float bulges = 0.16 * abs(sin(turn * 2.5 + v_chances.x * 9.0)) + 0.07 * abs(sin(turn * 4.0 - v_chances.y * 7.0));
	float d = length(at) / (0.76 + bulges);
	float worn = texture(wear_map, at * 0.22 + v_chances.xy * 3.0).g;
	float inside = (1.0 - d) * 1.6;
	inside = min(inside, (worn - smoothstep(0.2, 1.0, v_life) * 1.05) * 1.4 + 0.12);
	float lit = step(length(at - vec2(-0.16, 0.24)), 0.62);
	float heat = 1.0 - v_life;
	vec3 body = mix(tone_edge.rgb, tone_base.rgb, lit);
	if (play.w < 0.5) {
		body = heat > 0.72 ? mix(tone_base.rgb, tone_core.rgb, lit) : heat > 0.36 ? body : mix(tone_dark.rgb, tone_edge.rgb, lit * 0.8);
	}
	float soft = max(fwidth(inside), 0.0005);
	vec3 paint = mix(tone_dark.rgb, body, smoothstep(-soft, soft, inside - 0.07));
	ALBEDO = play.w < 0.5 ? paint : paint * sky_tint.rgb;
	ALPHA = smoothstep(0.0, soft * 1.5, inside);
	if (ALPHA < 0.01) {
		discard;
	}
}
