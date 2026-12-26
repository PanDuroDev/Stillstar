shader_type spatial;
// The crescent of a blow. UV.x follows the cut, UV.y runs from its hollow (0) to its cutting
// rim (1). It is sharp ahead, thickest behind the blade, and frays into fibres where it is old.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled, fog_disabled;

#include "effect_tones.gdshaderinc"

/// How far the blade has come; the crescent exists only behind it.
instance uniform vec4 sweep : instance_index(6) = vec4(0.0, 1.0, 0.5, 0.5);

// sweep.x is the head, sweep.y what is left of the picture, sweep.z the metres it spreads while
// it wears away, and sweep.w its thickness from 0 to 1.

void vertex() {
	VERTEX += NORMAL * sweep.z * (1.0 - sweep.y * sweep.y);
}

void fragment() {
	float x = clamp(UV.x, 0.0, 1.0);
	float behind = min(sweep.x, 1.0) - x;
	// Pointed at the head and drawn out to nothing at the tail.
	float point = pow(clamp(behind / 0.22, 0.0, 1.0), 0.7);
	float tail = pow(clamp(x / 0.5, 0.0, 1.0), 0.8);
	float thick = sweep.w * point * tail;
	float depth = (1.0 - UV.y) / max(thick, 0.001);
	float fibre = texture(wear_map, vec2(x * 0.8 + play.y, UV.y * 0.75)).r;
	float age = clamp(behind * 0.5, 0.0, 1.0) + (1.0 - sweep.y);
	// The hollow side breaks up first, and the rim is left as a thin line at the end.
	float wear = age * 1.15 + depth * 0.75 - 0.6;
	float inside = min((1.0 - depth) * thick * 3.0, (fibre - wear) * 1.3);
	inside = min(inside, (1.0 - UV.y) * 22.0 + 0.3) * step(0.0, behind);
	// Strokes of the brush run along the cut, through both colours.
	float stroke = texture(wear_map, vec2(x * 0.35 + play.y * 0.7, depth * 0.55 + 0.1)).r;
	float cool = max(step(0.5, depth + age * 0.5 - 0.1), step(0.76, stroke) * step(0.24, depth));
	vec4 paint = effect_paint(inside, 0.075, 9.0, cool);
	float soft = max(fwidth(depth), 0.001);
	// Fresh paint is nearly white from the rim inwards; the light then draws back to the rim.
	float heat = mix(0.16, 0.62, pow(clamp(1.0 - age * 3.2, 0.0, 1.0), 1.5)) - 0.25 * step(0.7, stroke);
	float rim = 1.0 - smoothstep(max(heat, 0.13) - soft, max(heat, 0.13) + soft, depth);
	paint.rgb = mix(paint.rgb, tone_core.rgb, rim * step(age, 0.85) * step(0.05, inside));
	ALBEDO = paint.rgb;
	ALPHA = paint.a;
}
