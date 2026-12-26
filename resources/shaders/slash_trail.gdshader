shader_type spatial;
// The sheet that a blade leaves behind it. UV.x runs from the oldest edge (0) to the newest (1),
// UV.y from the grip to the tip. The bright rim is the way of the tip itself.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled, fog_disabled;

#include "effect_tones.gdshaderinc"

void fragment() {
	float left = play.x;
	float fibre = texture(wear_map, vec2(UV.x * 0.5 + play.y, UV.y * 0.6)).r;
	float depth = 1.0 - UV.y;
	float thick = 0.75 * pow(UV.x, 0.7) * smoothstep(1.0, 0.9, UV.x) + 0.02;
	float inside = min((thick - depth) * 1.5, (fibre + UV.x * 0.9 - 0.55 - (1.0 - left)) * 1.2);
	vec4 paint = effect_paint(inside, 0.09, 9.0, smoothstep(0.4, 0.5, depth / thick));
	float soft = max(fwidth(depth), 0.001);
	// Nearly white right behind the blade, then only along the rim.
	float hot = 0.09 + 0.4 * smoothstep(0.72, 0.95, UV.x);
	paint.rgb = mix(paint.rgb, tone_core.rgb, 1.0 - smoothstep(hot - soft, hot + soft, depth));
	ALBEDO = paint.rgb;
	ALPHA = paint.a;
}
