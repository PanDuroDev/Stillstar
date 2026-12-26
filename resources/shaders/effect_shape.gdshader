shader_type spatial;
// Flat drawn shapes: bursts, cuts, rings, glints, tracers, and the fire of guns. They reach full
// size at once and nearly white, show their colour, cool, and tear open. See docs/effects.md.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled, fog_disabled;

#include "effect_tones.gdshaderinc"

// 0 burst, 1 cut along x, 2 ring or arc, 3 glint, 4 tracer along y, 5 muzzle fire along y.
uniform int kind = 0;
/// Metres towards the camera, so that a struck body does not hide its own hit.
uniform float pull = 0.6;

const float LANES = 13.0;
/// A tracer is never thinner than this on the screen, however far away it is.
const float LEAST_PIXELS = 5.0;

void vertex() {
	if (kind >= 4) {
		// Turns about its own length to face the camera.
		vec3 along = MODEL_MATRIX[1].xyz;
		vec3 place = MODEL_MATRIX[3].xyz + along * VERTEX.y;
		vec3 across = cross(normalize(along), normalize(CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz));
		float width = length(MODEL_MATRIX[0].xyz);
		if (kind == 4) {
			float away = max(-(VIEW_MATRIX * vec4(place, 1.0)).z, 0.0);
			width = max(width, effect_pixel(away, PROJECTION_MATRIX, VIEWPORT_SIZE) * LEAST_PIXELS);
		}
		place += normalize(across + vec3(0.00001, 0.0, 0.0)) * width * VERTEX.x;
		POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(place, 1.0);
	} else {
		vec3 middle = (VIEW_MATRIX * MODEL_MATRIX[3]).xyz;
		float nearer = 1.0 - min(pull / max(length(middle), 0.01), 0.5);
		float c = cos(play.z);
		float s = sin(play.z);
		vec2 corner = mat2(vec2(c, s), vec2(-s, c)) * VERTEX.xy * length(MODEL_MATRIX[0].xyz);
		POSITION = PROJECTION_MATRIX * vec4((middle + vec3(corner, 0.0)) * nearer, 1.0);
	}
}

// How far a place lies inside a needle of this length and half width, whose sides bend inwards.
float needle(vec2 at, float len, float width) {
	return width * pow(max(1.0 - abs(at.x) / max(len, 0.001), 0.0), 1.7) - abs(at.y);
}

void fragment() {
	vec2 at = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y * 2.0);
	float progress = play.x;
	float grown = 1.0 - pow(1.0 - clamp(progress * 3.0 + 0.45, 0.0, 1.0), 3.0);
	float d = length(at);
	float inside = -1.0;
	float ink = 0.14;
	// Nearly white as it appears; the light leaves first and the colour takes over.
	float core = mix(0.34, 1.5, smoothstep(0.12, 0.5, progress));
	float cool = 0.0;
	if (kind == 0) {
		// Needles of very unequal length; form.x is how much they lean along the blow.
		float where = (atan(at.y, at.x) / TAU + 0.5) * LANES;
		float lane = floor(where);
		float way = ((lane + 0.5) / LANES - 0.5) * TAU + (effect_chance(lane + 2.0) - 0.5) * 0.25;
		float ahead = max(cos(way), 0.0);
		float lean = mix(1.0, 0.4 + 0.6 * ahead + 0.25 * step(cos(way), -0.85), form.x);
		// Two needles in five are long, or the burst would be a cogwheel.
		float chance = effect_chance(lane);
		float reach = mix(mix(0.3, 0.5, chance), mix(0.8, 1.0, chance), step(0.6, chance)) * lean;
		reach = max(reach, step(0.93, ahead) * form.x) * grown;
		vec2 along = vec2(cos(way), sin(way));
		vec2 own = vec2(dot(at, along), dot(at, vec2(-along.y, along.x)));
		float out_at = d / max(reach, 0.01);
		inside = needle(own, reach, 0.17 * mix(1.0, 0.75, progress)) * 9.0;
		// The heart opens and leaves the tips flying outwards.
		inside = min(inside, (out_at - smoothstep(0.3, 1.0, progress) * 1.05) * 2.4 + step(progress, 0.3));
		cool = step(0.62, out_at + progress * 0.55);
	} else if (kind == 1) {
		// One long needle with two slivers beside it. It splits along its middle.
		float bow = 0.05 * (at.x * at.x - 0.35);
		vec2 on = vec2((at.x - 0.08) / mix(0.6, 1.0, grown), at.y - bow);
		float thin = pow(1.0 - progress, 0.6);
		float fibre = texture(wear_map, vec2(at.x * 0.3 + play.y, at.y * 1.3)).r;
		float body = needle(on, 1.0, 0.115 * thin);
		float side = 0.075 + 0.03 * effect_chance(4.0);
		body = max(body, needle(on - vec2(-0.28, side), 0.5, 0.026 * thin));
		body = max(body, needle(on - vec2(0.3, -side * 0.85), 0.42, 0.022 * thin));
		inside = body * 11.0;
		float split = smoothstep(0.35, 0.95, progress);
		inside = min(inside, (abs(on.y) - 0.055 * split * (0.4 + fibre)) * 30.0 + 2.0 * step(split, 0.0));
		inside -= split * fibre * (0.9 - 0.5 * at.x);
		// Brush strokes run through the colour.
		cool = max(step(0.5, progress + max(-at.x, 0.0) * 0.35), step(0.74, fibre) * step(0.12, progress));
		ink = 0.15;
	} else if (kind == 2) {
		// A stroke of a brush in a ring, with swells and gaps; form.x below 1 is the share of it
		// around the x axis. A thinner stroke follows within.
		float share = form.x <= 0.0 ? 1.0 : form.x;
		float turn = atan(at.y, at.x);
		float away = abs(turn) / PI;
		float ends = share >= 1.0 ? 1.0 : pow(clamp(1.0 - away / share, 0.0, 1.0), 0.8);
		float swell = share >= 1.0 ? 0.12 + 0.88 * pow(abs(sin(turn * 1.5 + play.y + progress)), 1.6) : 1.0;
		float width = mix(share < 1.0 ? 0.13 : 0.12, 0.02, smoothstep(0.0, 0.7, progress)) * ends * swell;
		float radius = mix(0.4, 0.84, grown) + 0.1 * progress;
		float worn = texture(wear_map, vec2(turn / TAU * 3.0, 0.3 + play.y)).r;
		inside = (width - abs(d - radius)) / 0.1;
		float echo = share >= 1.0 ? pow(abs(sin(turn * 1.5 + play.y + 1.4)), 3.0) : ends;
		inside = max(inside, (0.022 * echo * (1.0 - progress) - abs(d - radius * 0.8)) / 0.06);
		inside -= smoothstep(0.25, 1.0, progress) * worn * 1.6;
		cool = step(d, radius - width * 0.25);
		core = mix(0.45, 1.6, smoothstep(0.1, 0.45, progress));
	} else if (kind == 3) {
		// Long thin arms, and short ones between them: a glint of metal.
		float open = progress < 0.25 ? 0.6 + progress * 1.6 : 1.0 - pow((progress - 0.25) / 0.75, 2.0);
		float arms = max(needle(at.yx, open, 0.13 * open), needle(at, open * 0.72, 0.12 * open));
		vec2 slanted = vec2(at.x + at.y, at.y - at.x) * 0.7071;
		arms = max(arms, max(needle(slanted, open * 0.34, 0.09 * open), needle(slanted.yx, open * 0.34, 0.09 * open)));
		inside = arms * 9.0;
		core = 0.4;
		cool = step(0.55, d + progress * 0.3);
	} else if (kind == 4) {
		// form.x is the share of the way that the tail covers. It runs from the lower end up.
		float y = 1.0 - UV.y;
		float tail = form.x <= 0.0 ? 0.35 : form.x;
		float head = progress * (1.0 + tail);
		float back = (head - y) / tail;
		float width = step(0.0, back) * max(1.0 - back, 0.0) * smoothstep(-0.02, 0.06, back);
		// The old end breaks into dashes.
		width *= step(texture(wear_map, vec2(y * 3.0 + play.y, 0.4)).r * 0.75, 1.15 - back);
		inside = (width - abs(at.x)) * 0.8;
		ink = 0.2;
		cool = step(0.45, back);
		core = 0.3;
	} else {
		// 0 a pistol's three leaves, 1 a rifle's long flame, 2 the cross of a sniper's brake.
		float y = 1.0 - UV.y;
		float shrink = 1.0 - progress * progress;
		float leaf = 0.0;
		if (play.w < 0.5) {
			leaf = 0.5 * pow(max(1.0 - y, 0.0), 1.2) * smoothstep(0.0, 0.12, y) - abs(at.x) * 1.5;
			// The two at its sides are shorter and lean outwards.
			vec2 side = vec2(y * 0.8 + abs(at.x) * 0.6, abs(at.x) * 0.8 - y * 0.6);
			leaf = max(leaf, (0.24 * pow(max(1.0 - side.x / 0.62, 0.0), 1.2) - abs(side.y)) * 1.4);
		} else if (play.w < 1.5) {
			leaf = 0.42 * pow(max(1.0 - y, 0.0), 0.7) * smoothstep(0.0, 0.1, y) - abs(at.x) * 1.5;
			float notch = abs(fract(y * 3.0 - progress) - 0.5) * 0.24;
			leaf -= notch * smoothstep(0.1, 0.6, y);
		} else {
			leaf = 0.34 * pow(max(1.0 - y, 0.0), 0.8) * smoothstep(0.0, 0.06, y) - abs(at.x) * 1.4;
			float jet = 0.16 * (1.0 - abs(at.x)) - abs(y - 0.1 - abs(at.x) * 0.12);
			leaf = max(leaf, jet * 1.8);
		}
		inside = leaf - (1.0 - shrink) * (0.25 + 0.5 * texture(wear_map, vec2(at.x * 0.4, y * 0.5 + play.y)).g);
		ink = 0.07;
		core = 0.11 + progress * 0.45;
		cool = step(0.72, y + progress * 0.4);
	}
	vec4 paint = effect_paint(inside, ink, core, cool);
	ALBEDO = paint.rgb;
	ALPHA = paint.a;
	if (ALPHA < 0.01) {
		discard;
	}
}
