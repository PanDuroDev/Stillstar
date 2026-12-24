shader_type spatial;
// The drawn shapes of a blow, always turned to the camera. They keep hard edges and three flat
// tones, so they stand out in daylight, and they end by wearing away instead of by fading.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled, fog_disabled;

// 0 burst of spikes, 1 cut along x, 2 torn ring.
uniform int shape = 0;
uniform vec4 color : source_color = vec4(0.72, 1.0, 0.1, 1.0);
uniform vec4 accent : source_color = vec4(0.2, 0.06, 0.5, 1.0);
/// Metres towards the camera, so that the body that was struck does not hide its own hit.
uniform float pull = 0.7;
instance uniform float progress = 0.0;
instance uniform float seed = 0.0;
instance uniform float turn = 0.0;

float hash(float p) {
	return fract(sin(p * 91.345 + seed * 7.7) * 47453.5453);
}

void vertex() {
	vec3 middle = (VIEW_MATRIX * MODEL_MATRIX[3]).xyz;
	float nearer = 1.0 - min(pull / max(length(middle), 0.01), 0.5);
	// Rings stay upright, because they are open towards the ground.
	float c = shape == 2 ? 1.0 : cos(turn);
	float s = shape == 2 ? 0.0 : sin(turn);
	vec2 corner = mat2(vec2(c, s), vec2(-s, c)) * VERTEX.xy * length(MODEL_MATRIX[0].xyz);
	POSITION = PROJECTION_MATRIX * vec4((middle + vec3(corner, 0.0)) * nearer, 1.0);
}

void fragment() {
	vec2 at = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y * 2.0);
	float d = length(at);
	float grown = 1.0 - pow(1.0 - clamp(progress * 1.6, 0.0, 1.0), 4.0);
	// How deep inside the shape: 0 at its edge, 1 at its heart.
	float inside;
	if (shape == 0) {
		float lanes = 11.0;
		float where = (atan(at.y, at.x) / TAU + 0.5) * lanes;
		float lane = floor(where);
		float reach = mix(0.35, 1.0, pow(hash(lane), 1.3)) * mix(0.55, 1.0, grown);
		float out_at = d / reach;
		float spike = 1.0 - out_at - abs(fract(where) - 0.5) * 2.0 * mix(0.0, 1.0, smoothstep(0.0, 0.45, out_at));
		// The heart opens first and leaves the tips flying outwards.
		inside = min(spike, (out_at - smoothstep(0.4, 1.0, progress) * 1.05) * 3.0 + step(progress, 0.4));
	} else if (shape == 1) {
		float along = abs(at.x) / mix(0.3, 1.0, grown);
		float width = 0.14 * pow(1.0 - progress, 1.4) * pow(max(1.0 - along, 0.0), 0.8);
		inside = (width - abs(at.y)) / 0.11;
	} else {
		float where = atan(at.y, at.x) / TAU * 18.0;
		float ragged = mix(hash(floor(where)), hash(floor(where) > 7.5 ? -9.0 : floor(where) + 1.0), smoothstep(0.0, 1.0, fract(where)));
		float width = 0.2 * pow(1.0 - progress, 1.3) * mix(0.15, 1.0, ragged) * smoothstep(-0.8, -0.1, at.y);
		inside = (width - abs(d - mix(0.3, 0.88, grown))) / 0.14;
	}
	float soft = max(fwidth(inside), 0.001);
	vec3 paint = mix(accent.rgb, color.rgb, smoothstep(-soft, soft, inside - 0.13));
	ALBEDO = mix(paint, vec3(1.0), smoothstep(-soft, soft, inside - 0.36)) * 1.25;
	ALPHA = smoothstep(0.0, soft * 1.5, inside);
}
