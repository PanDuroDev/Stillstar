// What all drawn effects share: the four colours of an EffectTone, and the rule that turns the
// depth inside a shape into ink, body, and core. EffectStage sets the instance values.

instance uniform vec4 tone_base : source_color, instance_index(0) = vec4(0.8, 0.8, 0.8, 1.0);
instance uniform vec4 tone_core : source_color, instance_index(1) = vec4(1.0);
instance uniform vec4 tone_edge : source_color, instance_index(2) = vec4(0.5, 0.5, 0.55, 1.0);
instance uniform vec4 tone_dark : source_color, instance_index(3) = vec4(0.05, 0.05, 0.08, 1.0);
/// Progress from 0 to 1, a seed, a turn in radians, and a variant.
instance uniform vec4 play : instance_index(4) = vec4(0.0);
/// What it means is up to each shader.
instance uniform vec4 form : instance_index(5) = vec4(0.0);

/// Fibres, lumps, and cracks: how soon each spot wears away. See tools/build_effect_textures.py.
uniform sampler2D wear_map : repeat_enable, filter_linear_mipmap;

float effect_chance(float p) {
	return fract(sin(p * 91.345 + play.y * 7.7) * 47453.5453);
}

// Metres that one pixel covers at this distance.
float effect_pixel(float away, mat4 projection, vec2 viewport) {
	return away * 2.0 / max(abs(projection[1][1]) * viewport.y, 1.0);
}

// `inside` is 0 at the rim of a shape and grows inwards. Ink fills up to `ink`, the core begins
// at `core`, and `cool` turns the body into its second colour.
vec4 effect_paint(float inside, float ink, float core, float cool) {
	float soft = max(fwidth(inside), 0.0005);
	// Ink never gets thinner than the screen can show.
	ink = max(ink, soft * 1.3);
	vec3 body = mix(tone_base.rgb, tone_edge.rgb, cool);
	vec3 paint = mix(tone_dark.rgb, body, smoothstep(-soft, soft, inside - ink));
	paint = mix(paint, tone_core.rgb, smoothstep(-soft, soft, inside - core));
	return vec4(paint, smoothstep(0.0, soft * 1.5, inside));
}

// Ink along the edges of a triangle whose corners lie at (0, 0), (1, 0), and (0.5, 1).
vec3 effect_inked(vec3 paint, vec2 at) {
	float gap = min(at.x - at.y * 0.5, 1.0 - at.x - at.y * 0.5);
	float width = max(0.06, fwidth(gap) * 1.2);
	return mix(tone_dark.rgb, paint, step(width, gap));
}
