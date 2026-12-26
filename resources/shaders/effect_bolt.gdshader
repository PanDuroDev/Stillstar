shader_type spatial;
// A projectile of an enemy in one draw: a head that faces the eye and a tail that lies along its
// way. Its heart is ink within a bright rim, where the player's shots have a white heart, so the
// two are told apart in any colour. The motif of the shooter's tone gives the outline.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled, fog_disabled;

#include "effect_tones.gdshaderinc"

// play.x is the seconds since the launch, play.y a seed, play.w the EffectTone.Motif. form.x is
// the radius of the head and form.y the length of the tail in metres. UV2.x is 1 for the head.

/// The head's radius is never less than this share of the picture's height, so that a far shot
/// is still seen coming.
const float LEAST_SHARE = 0.019;
/// Drawn this many times a second, as by hand.
const float BEATS = 15.0;

varying flat float v_is_head;

float spin_of(float motif) {
	// Thorns roll, glass and petals whirl, a sickle spins, and the others keep their point ahead.
	return motif == 1.0 ? 5.0 : motif == 3.0 ? 9.0 : motif == 4.0 ? 7.0 : motif == 5.0 ? 16.0 : motif == 8.0 ? 4.0 : 0.0;
}

// Thorns and glass are all points and gaps, and need more room than a full shape to be seen.
float room_of(float motif) {
	return motif == 1.0 ? 2.1 : motif == 3.0 ? 1.6 : 1.0;
}

void vertex() {
	v_is_head = UV2.x;
	vec3 middle = MODEL_MATRIX[3].xyz;
	vec3 along = -normalize(MODEL_MATRIX[2].xyz);
	vec3 seen = (VIEW_MATRIX * vec4(middle, 1.0)).xyz;
	float least = effect_pixel(max(-seen.z, 0.0), PROJECTION_MATRIX, VIEWPORT_SIZE) * VIEWPORT_SIZE.y * LEAST_SHARE;
	float radius = max(form.x, least) * room_of(play.w);
	if (UV2.x > 0.5) {
		vec2 way = (VIEW_MATRIX * vec4(along, 0.0)).xy;
		float turn = atan(way.y, way.x) * smoothstep(0.1, 0.3, length(way)) + play.x * spin_of(play.w);
		vec2 corner = mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn))) * VERTEX.xy * radius * 2.0;
		POSITION = PROJECTION_MATRIX * vec4(seen + vec3(corner, 0.05), 1.0);
	} else {
		// The tail grows out of the place where the shot began.
		float reach = form.y * smoothstep(0.0, 0.12, play.x);
		vec3 across = normalize(cross(along, normalize(CAMERA_POSITION_WORLD - middle)) + vec3(0.00001, 0.0, 0.0));
		vec3 place = middle - along * reach * (0.5 - VERTEX.y) + across * VERTEX.x * radius * 1.9;
		POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(place, 1.0);
	}
}

float needle(vec2 at, float len, float width) {
	return width * pow(max(1.0 - abs(at.x) / len, 0.0), 1.5) - abs(at.y);
}

// The part of a turn that lies nearest, of so many arms, as a place along and across that arm.
vec2 arm(vec2 at, float arms) {
	float turn = atan(at.y, at.x);
	float own = (fract(turn / TAU * arms + 0.5) - 0.5) / arms * TAU;
	return vec2(cos(own), sin(own)) * length(at);
}

float head_of(int motif, vec2 at, float beat) {
	float d = length(at);
	if (motif == 1) {
		// Three barbed thorns.
		vec2 on = arm(at, 3.0);
		float barb = needle(vec2(on.x - 0.45, abs(on.y) - (on.x - 0.42) * -0.7 - 0.1), 0.2, 0.09);
		return max(max(needle(on, 1.0, 0.34), barb), 0.28 - d);
	}
	if (motif == 2) {
		// A lump of fire whose tongues trail behind.
		float tongue = texture(wear_map, vec2(at.y * 0.5 + play.y, at.x * 0.3 + beat * 0.13)).g;
		return 0.62 - d * (at.x > 0.0 ? 1.0 : 0.72) + (tongue - 0.5) * 0.6 * smoothstep(0.35, -0.6, at.x);
	}
	if (motif == 3) {
		// Four blades of glass, bent like the vanes of a wheel. Never a ring: over the player's
		// head that would be a halo.
		float bend = d * 1.1;
		vec2 on = arm(mat2(vec2(cos(bend), -sin(bend)), vec2(sin(bend), cos(bend))) * at, 4.0);
		return max(min(needle(on, 1.0, 0.5), 0.5 * (on.x + 0.1)), 0.3 - d);
	}
	if (motif == 4) {
		// A flower of five petals, each with a notch.
		vec2 on = arm(at, 5.0);
		return 0.33 - length(vec2((on.x - 0.5) * 0.72, on.y)) - 0.18 * step(0.72, on.x) * max(0.0, 0.2 - abs(on.y));
	}
	if (motif == 5) {
		// A sickle.
		return min(0.95 - d, length(at - vec2(0.34, 0.0)) - 0.74);
	}
	if (motif == 6) {
		// A torn blot.
		float torn = texture(wear_map, vec2(atan(at.y, at.x) / TAU * 2.0, beat * 0.21 + play.y)).r;
		return 0.5 + 0.42 * torn - d;
	}
	if (motif == 7) {
		// A crown of four long points.
		vec2 on = arm(at, 4.0);
		return max(needle(on, 1.0, 0.26), 0.34 - d);
	}
	if (motif == 8) {
		// A block of iron.
		vec2 on = abs(at);
		return 0.62 - max(on.x, on.y) - 0.3 * max(on.x + on.y - 0.95, 0.0);
	}
	if (motif == 9) {
		// A ball of sparks that is another one at every beat.
		vec2 on = arm(at, 7.0);
		float lane = floor((atan(at.y, at.x) / TAU + 0.5) * 7.0);
		return max(needle(on, mix(0.5, 1.0, effect_chance(lane + beat * 5.0)), 0.16), 0.36 - d);
	}
	// A slug with a point.
	return min(0.44 - abs(at.y), 0.92 - abs(at.x) - abs(at.y) * 0.95);
}

// `s` runs from the head, 0, to the end of the tail, 1, and `x` from side to side.
float tail_of(int motif, float s, float x, float beat) {
	float left = 1.0 - s;
	float worn = texture(wear_map, vec2(s * 0.8 + play.y - beat * 0.09, x * 0.3 + 0.5)).r;
	float torn = (worn - 0.45) * s * 1.1;
	if (motif == 1) {
		// A feathered shaft.
		float vane = step(0.45, fract(s * 8.0 - abs(x) * 1.1)) * 0.62 * left * smoothstep(0.1, 0.3, s);
		return max(0.16 * left, vane) - abs(x);
	}
	if (motif == 3) {
		// A pane that breaks into slanted pieces.
		return 0.55 * left - abs(x) - 0.5 * step(fract(s * 5.0 + x * 0.7), 0.1 + 0.4 * s);
	}
	if (motif == 4) {
		// Two ribbons that wind about each other.
		float wave = sin(s * 9.0 - beat * 0.8) * 0.5 * smoothstep(0.0, 0.25, s);
		return 0.2 * left - min(abs(x - wave), abs(x + wave));
	}
	if (motif == 5) {
		// The blade is seen again and again behind itself.
		float on = fract(s * 4.0 + x * x * 0.8);
		return min((0.32 * left + 0.05 - abs(on - 0.4)) * 0.6, 0.8 * left + 0.1 - abs(x));
	}
	if (motif == 8) {
		return (floor(left * 5.0) / 5.0) * 0.6 - abs(x) - step(fract(s * 5.0), 0.16);
	}
	if (motif == 9) {
		float at = s * 6.0;
		float bend = mix(effect_chance(floor(at) + beat), effect_chance(floor(at) + 1.0 + beat), fract(at)) - 0.5;
		return 0.17 * left + 0.03 - abs(x - bend * 1.2 * smoothstep(0.0, 0.2, s));
	}
	if (motif == 2 || motif == 6) {
		return 0.75 * pow(left, 0.8) - abs(x + 0.2 * sin(s * 6.0 - beat)) - torn;
	}
	return 0.42 * left - abs(x) - torn * 0.5;
}

void fragment() {
	int motif = int(play.w + 0.5);
	float beat = floor(play.x * BEATS);
	vec4 paint;
	if (v_is_head > 0.5) {
		vec2 at = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y * 2.0);
		// It throbs, so that even one that comes straight at the eye is alive.
		at *= 1.0 + 0.1 * mod(beat, 2.0);
		float inside = head_of(motif, at, beat);
		float soft = max(fwidth(inside), 0.0005);
		paint = effect_paint(inside, room_of(play.w) > 1.0 ? 0.06 : 0.035, 9.0, 0.0);
		// Colour, a hot line within it, and the heart of ink.
		paint.rgb = mix(paint.rgb, tone_core.rgb, smoothstep(-soft, soft, inside - 0.13));
		paint.rgb = mix(paint.rgb, tone_dark.rgb, smoothstep(-soft, soft, inside - 0.19));
	} else {
		float s = UV.y;
		float inside = tail_of(motif, s, UV.x * 2.0 - 1.0, beat);
		paint = effect_paint(inside, 0.045, mix(0.16, 0.7, s), step(0.55, s));
	}
	ALBEDO = paint.rgb;
	ALPHA = paint.a;
	if (ALPHA < 0.01) {
		discard;
	}
}
