shader_type spatial;
// Slanted crystals that a great blow drives out of the ground in a ring and that break off at
// once. They are solid, so they hide only what stands right behind them.
render_mode unshaded, cull_disabled, shadows_disabled;

#include "effect_tones.gdshaderinc"

// form.x is the radius of the ring and form.y the tallest height. UV2.x numbers the crystals.

varying flat float v_shade;
varying float v_up;

void vertex() {
	float id = UV2.x;
	float turn = (id + (effect_chance(id * 9.0) - 0.5) * 0.05) * TAU + play.y;
	vec3 out_way = vec3(cos(turn), 0.0, sin(turn));
	float tall = form.y * mix(0.4, 1.0, effect_chance(id * 5.0 + 1.0));
	float rise = 1.0 - pow(1.0 - clamp(play.x * 5.0, 0.0, 1.0), 3.0);
	float thin = 1.0 - smoothstep(0.35, 1.0, play.x + effect_chance(id * 3.0) * 0.15);
	vec3 side = vec3(-out_way.z, 0.0, out_way.x);
	vec3 up = normalize(vec3(0.0, 1.0, 0.0) + out_way * 0.75);
	vec3 deep = cross(side, up);
	float width = tall * 0.17 * thin;
	v_up = VERTEX.y;
	vec3 place = out_way * form.x * mix(0.8, 1.15, effect_chance(id * 7.0));
	VERTEX = place + up * VERTEX.y * tall * rise * mix(0.6, 1.0, thin) + (side * VERTEX.x + deep * VERTEX.z) * width;
	v_shade = NORMAL.x;
}

void fragment() {
	vec3 paint = v_shade > 0.3 ? tone_base.rgb : v_shade > -0.3 ? tone_core.rgb : tone_edge.rgb;
	// It cools from its foot upwards, and ink runs along its edges.
	paint = mix(paint, tone_edge.rgb, step(v_up, smoothstep(0.15, 0.8, play.x) * 1.1));
	ALBEDO = effect_inked(mix(tone_dark.rgb, paint, step(0.1, v_up)), UV);
	if (texture(wear_map, vec2(v_up * 0.7, v_shade + play.y)).r < smoothstep(0.4, 1.0, play.x)) {
		discard;
	}
}
