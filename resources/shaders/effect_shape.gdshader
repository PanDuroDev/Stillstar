shader_type spatial;
// Flat drawn shapes: bursts, cuts, rings, glints, tracers, and the fire of guns. They reach full
// size at once, hold hard edges, and end by wearing away. See docs/effects.md.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled, fog_disabled;

#include "effect_tones.gdshaderinc"

// 0 burst, 1 cut along x, 2 ring or arc, 3 glint, 4 tracer along y, 5 muzzle fire along y.
uniform int kind = 0;
/// Metres towards the camera, so that a struck body does not hide its own hit.
uniform float pull = 0.6;

const float LANES = 11.0;

void vertex() {
	if (kind >= 4) {
		// Turns about its own length to face the camera.
		vec3 along = MODEL_MATRIX[1].xyz;
		vec3 across = cross(normalize(along), normalize(CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz));
		across = normalize(across + vec3(0.00001, 0.0, 0.0)) * length(MODEL_MATRIX[0].xyz);
		vec3 place = MODEL_MATRIX[3].xyz + along * VERTEX.y + across * VERTEX.x;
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

void fragment() {
	vec2 at = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y * 2.0);
	float progress = play.x;
	float grown = 1.0 - pow(1.0 - clamp(progress * 3.0 + 0.35, 0.0, 1.0), 3.0);
	float d = length(at);
	float inside = -1.0;
	float ink = 0.17;
	float core = 0.42;
	float cool = 0.0;
	if (kind == 0) {
		// Spikes, long along the blow and short against it; form.x is how much they lean.
		float angle = atan(at.y, at.x);
		float where = (angle / TAU + 0.5) * LANES;
		float lane = floor(where);
		float lane_way = cos(((lane + 0.5) / LANES - 0.5) * TAU);
		float lean = mix(1.0, 0.34 + 0.66 * pow(max(lane_way, 0.0), 1.5) + 0.12 * step(lane_way, -0.8), form.x);
		float reach = mix(0.45, 1.0, effect_chance(lane)) * lean * grown;
		float out_at = d / max(reach, 0.01);
		float spike = 1.0 - out_at - abs(fract(where) - 0.5) * 2.0 * smoothstep(0.0, 0.5, out_at) * 1.05;
		// The heart opens and leaves the tips flying outwards.
		inside = min(spike, (out_at - smoothstep(0.25, 1.0, progress) * 1.08) * 2.6 + step(progress, 0.25));
		cool = smoothstep(0.55, 0.62, out_at + progress * 0.35);
		core = 0.42 + progress * 0.6;
	} else if (kind == 1) {
		// A lens that is thickest ahead of its middle, frayed behind.
		float along = at.x / mix(0.55, 1.0, grown);
		float lens = pow(max(1.0 - abs(along), 0.0), 0.75) * (1.0 + 0.35 * along);
		float width = 0.15 * lens * pow(1.0 - progress, 0.8);
		float frayed = texture(wear_map, vec2(along * 0.35 + play.y, at.y * 0.9)).r;
		inside = (width - abs(at.y - 0.05 * (along * along - 0.4))) / 0.11;
		inside -= smoothstep(0.35, 1.0, progress) * (0.5 + 0.5 * (1.0 - along) * 0.5) * frayed;
		cool = smoothstep(0.42, 0.5, progress + max(-along, 0.0) * 0.5);
		ink = 0.24;
		core = 0.52 + progress * 0.7;
	} else if (kind == 2) {
		// A ring, or with form.x below 1 the arc of it around the x axis; it thins at its ends.
		float share = form.x <= 0.0 ? 1.0 : form.x;
		float away = abs(atan(at.y, at.x)) / PI;
		float ends = share >= 1.0 ? 1.0 : pow(clamp(1.0 - away / share, 0.0, 1.0), 0.6);
		float width = mix(share < 1.0 ? 0.16 : 0.11, 0.03, smoothstep(0.0, 0.6, progress)) * ends;
		float radius = mix(0.35, 0.86, grown) + 0.08 * progress;
		float worn = texture(wear_map, vec2(atan(at.y, at.x) / TAU * 3.0, 0.3 + play.y)).r;
		inside = (width - abs(d - radius)) / 0.1 - smoothstep(0.3, 1.0, progress) * worn * 1.6;
		cool = step(d, radius);
		ink = 0.2;
		core = 0.8;
	} else if (kind == 3) {
		// Four thin arms: a glint of metal.
		float open = 1.0 - abs(progress * 2.0 - 0.7) / 1.3;
		vec2 arms = abs(at) / max(vec2(0.62, 1.0) * open, 0.01);
		inside = (1.0 - pow(arms.x, 0.5) - pow(arms.y, 0.5)) * 1.4;
		ink = 0.09;
		core = 0.5;
	} else if (kind == 4) {
		// form.x is the share of the way that the tail covers. It runs from the lower end up.
		float y = 1.0 - UV.y;
		float tail = form.x <= 0.0 ? 0.35 : form.x;
		float head = progress * (1.0 + tail);
		float back = (head - y) / tail;
		float width = step(0.0, back) * max(1.0 - back, 0.0) * smoothstep(-0.02, 0.06, back);
		inside = (width - abs(at.x)) * 0.8;
		ink = 0.2;
		cool = smoothstep(0.4, 0.55, back);
		core = 0.36;
	} else {
		// 0 a pistol's three leaves, 1 a rifle's long flame, 2 the cross of a sniper's brake.
		float y = 1.0 - UV.y;
		float shrink = 1.0 - progress * progress;
		float leaf = 0.0;
		if (play.w < 0.5) {
			leaf = 0.55 * pow(max(sin(PI * pow(y, 0.55)), 0.0), 1.4) - abs(at.x) * 1.5;
			float side = abs(at.x) - y * 0.95;
			leaf = max(leaf, (0.26 * sin(PI * clamp(y * 1.7, 0.0, 1.0)) - abs(side)) * 1.3);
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
		ink = 0.09;
		core = 0.27 + progress * 0.4;
		cool = smoothstep(0.55, 0.62, y);
	}
	vec4 paint = effect_paint(inside, ink, core, cool);
	ALBEDO = paint.rgb;
	ALPHA = paint.a;
	if (ALPHA < 0.01) {
		discard;
	}
}
