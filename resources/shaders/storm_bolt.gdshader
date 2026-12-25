shader_type spatial;
// A stroke of lightning. The mesh never changes: a vertex only knows the numbers of its point
// and of the points before and after it, and StormBolt sends the points of each stroke. The
// layers lie in the mesh one after the other, so ink never covers the core of the next piece.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled, fog_disabled;

// play: how far the leader has come, a seed, the power of the light, and how much has worn away.
// form.x is 1 inside the clouds.
#include "effect_tones.gdshaderinc"

// StormStrike.POINTS
uniform vec4 points[138];
/// Half the body's width in metres, and the least of it far away in thousandths of the picture's height.
uniform float width = 1.0;
uniform float least = 4.2;

const float GLOW = 9.0;

varying float side;
varying float reach;
varying flat float layer;
varying float haze;

void vertex() {
	vec4 here = points[int(VERTEX.x)];
	vec3 before = points[int(VERTEX.y)].xyz;
	vec3 after = points[int(VERTEX.z)].xyz;
	side = UV.x;
	layer = UV.y;
	reach = UV2.x;
	vec3 seen = (VIEW_MATRIX * MODEL_MATRIX * vec4(here.xyz, 1.0)).xyz;
	vec3 along = mat3(VIEW_MATRIX) * (after - before);
	vec3 across = cross(along, seen);
	across /= max(length(across), 0.0001);
	float pixel = max(-seen.z, 0.1) * 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	haze = clamp(length(seen) / 1500.0, 0.0, 1.0);
	float thin = least * 0.001 * VIEWPORT_SIZE.y * pixel * mix(1.0, 0.85, haze);
	// Thin twigs keep more of the least width, or they would break up into dots.
	float body = max(width * here.w, thin * sqrt(here.w)) * mix(0.6, 1.0, play.z);
	float size = layer < 0.5 ? body * GLOW * play.z : layer < 1.5 ? body * 1.3 + pixel * 0.7 * here.w : layer < 2.5 ? body : body * 0.5;
	POSITION = PROJECTION_MATRIX * vec4(seen + across * side * size, 1.0);
}

void fragment() {
	if (reach > play.x) {
		discard;
	}
	float worn = texture(wear_map, vec2(reach * 5.0 + play.y, side * 0.12 + play.y * 3.0)).r;
	float left = smoothstep(play.w - 0.1, play.w + 0.02, worn + 0.02);
	vec3 paint = layer < 0.5 ? tone_edge.rgb : layer < 1.5 ? tone_dark.rgb : layer < 2.5 ? tone_base.rgb : tone_core.rgb;
	float alpha = left;
	if (layer < 0.5) {
		float falls = 1.0 - abs(side);
		alpha = falls * falls * 0.38 * play.z * (1.0 - play.w);
	} else if (layer < 1.5) {
		alpha *= 0.75;
	}
	alpha *= layer < 0.5 ? 1.0 : 1.0 - smoothstep(0.7, 1.0, abs(side));
	// It comes out of the clouds, or shows only through their gaps.
	alpha *= smoothstep(0.0, 0.1, reach);
	float gaps = texture(wear_map, vec2(reach * 1.3 + play.y * 5.0, 0.4)).g;
	alpha *= mix(1.0, smoothstep(0.25, 0.5, gaps) * (1.0 - smoothstep(0.85, 1.0, reach)), form.x);
	ALBEDO = paint;
	ALPHA = alpha * mix(1.0, 0.7, haze);
}
