shader_type canvas_item;
// Cut shapes at the edges of the picture, one form for each great moment, and the beat of a low
// health. It reads nothing of the picture and leaves its middle and its lower corners free,
// where the enemies and the player's own signs are. EffectScreen sets everything.

// EffectScreen.Form: 0 nothing, 1 strokes, 2 splinters, 3 fall, 4 spikes, 5 corners, 6 blades,
// 7 rise, 8 inwards.
uniform int form = 0;
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float power : hint_range(0.0, 1.0) = 1.0;
uniform float strength : hint_range(0.0, 1.0) = 1.0;
/// Where it came from: x to the right, y ahead.
uniform vec2 side = vec2(0.0);
uniform float grain = 0.0;
uniform float aspect = 1.78;
uniform vec4 base : source_color = vec4(1.0);
uniform vec4 core : source_color = vec4(1.0);
uniform vec4 dark : source_color = vec4(0.05, 0.05, 0.1, 1.0);
uniform float low : hint_range(0.0, 1.0) = 0.0;
uniform float beat : hint_range(0.0, 1.0) = 0.0;
uniform vec4 low_color : source_color = vec4(1.0, 0.28, 0.3, 1.0);
uniform vec4 low_dark : source_color = vec4(0.05, 0.05, 0.1, 1.0);

const float INK = 0.012;

float hash(float p) {
	return fract(sin(p * 57.31 + 3.7) * 43758.5453);
}

// Wedges that stand on the rim and point at the middle; `long` is how far they reach in.
float strokes(vec2 at, float lanes, float share, float long, float seed) {
	float turn = (atan(at.y, at.x) + 0.1 * length(at)) / TAU * lanes;
	float lane = floor(turn);
	float chance = hash(lane + seed);
	float start = 1.36 - long * mix(0.35, 1.0, hash(lane * 1.7 + seed));
	float width = pow(clamp((length(at) - start) / 0.6, 0.0, 1.0), 1.4) * 0.5;
	float own = abs(fract(turn) - 0.5);
	return (width - own) * step(chance, share) * TAU / lanes - 0.004 - step(share, chance);
}

// Torn teeth that stand on an edge. `away` is the distance from it and `along` the place on it.
float teeth(float away, float along, float size, float depth, float seed) {
	float place = along / size + away * 0.9 / size * 0.35;
	float lane = floor(place);
	float tall = depth * mix(0.3, 1.0, pow(hash(lane + seed), 1.5));
	float own = abs(fract(place) - 0.5) * 2.0;
	return (pow(max(1.0 - away / tall, 0.0), 1.6) - own) * size * 0.5 - 0.004 - step(tall, away);
}

void fragment() {
	// Both in halves of the picture's height, so that shapes keep their form on any screen.
	vec2 at = vec2((UV.x * 2.0 - 1.0), 1.0 - UV.y * 2.0);
	vec2 metre = vec2(at.x * aspect, at.y);
	float from_side = (1.0 - abs(at.x)) * aspect;
	float from_top = 1.0 - at.y;
	// Nothing grows over hints, health, and weapons at the lower edge.
	float free = 1.0 - smoothstep(0.7, 0.8, UV.y);
	float left = 1.0 - progress;
	// At its full size at once, then it draws back and tears.
	float grown = left * left * (3.0 - 2.0 * left);
	float drawn = floor(progress * 5.0) * 7.0 + grain;
	float inside = -1.0;
	float hot = 0.03;
	float blade = -1.0;
	if (form == 1) {
		vec2 seen = at - vec2(side.x, 0.0) * 0.15;
		inside = strokes(seen, 58.0, 0.42, (0.35 + 0.4 * power) * grown, drawn);
		hot = 0.012;
	} else if (form == 2) {
		// Splinters from the side of the blow; one from ahead or behind shows on both.
		float same = 0.5 + 0.5 * side.x * sign(at.x);
		float depth = (0.3 + 0.45 * power) * mix(0.3, 1.0, smoothstep(0.2, 0.7, same)) * grown * free + 0.001;
		inside = teeth(from_side, at.y + 0.3 * sign(at.x), 0.4, depth, grain + sign(at.x));
		inside = max(inside, teeth(from_side, at.y, 0.15, depth * 0.45, grain * 2.0));
		hot = 0.16;
	} else if (form == 3) {
		// The air above rushes down at both sides.
		float wide = smoothstep(0.35, 0.7, abs(at.x));
		inside = teeth(from_top, metre.x, 0.075, (0.4 + 0.7 * power) * wide * grown + 0.001, grain);
	} else if (form == 4) {
		// One long spike from either side.
		float away = from_side / (aspect * 0.62 * grown + 0.001);
		inside = 0.075 * grown * pow(max(1.0 - away, 0.0), 1.8) - abs(at.y - 0.02 * sign(at.x)) - 0.004;
	} else if (form == 5) {
		// A pair of blades from every corner; the lower two are cut off by `free`.
		vec2 corner = vec2(aspect, 1.0) - abs(metre);
		vec2 way = normalize(vec2(aspect, 1.0));
		float on = dot(corner, way);
		float beside = dot(corner, vec2(-way.y, way.x));
		float reach = (0.5 + 0.5 * power) * grown * free + 0.001;
		inside = 0.1 * pow(max(1.0 - on / reach, 0.0), 1.5) - abs(beside);
		inside = max(inside, 0.05 * pow(max(1.0 - on / (reach * 0.7), 0.0), 1.5) - abs(beside - 0.16)) - 0.004;
	} else if (form == 6) {
		// Two great blades come down from the upper corners, wait, and leave. Each has a thin one
		// of its owner's colour beside it.
		float shown = smoothstep(0.0, 0.12, progress) * (1.0 - smoothstep(0.75, 1.0, progress));
		float wide = shown * (at.x < 0.0 ? 0.62 : 0.44);
		float tall = shown * (at.x < 0.0 ? 1.15 : 1.5);
		float down = pow(max(1.0 - from_top / (tall + 0.001), 0.0), 1.2);
		inside = wide * down - from_side - 0.004;
		blade = 0.03 * down - abs(from_side - (wide + 0.075) * down) - 0.004;
		inside = max(inside, blade);
		hot = 9.0;
	} else if (form == 7) {
		// Slivers rise at both sides.
		vec2 cell = vec2(from_side * 9.0, at.y * 2.6 - progress * 2.2);
		float lane = floor(cell.x);
		cell.y += hash(lane + grain) * 3.0;
		vec2 own = abs(fract(cell) - 0.5);
		float shown = step(lane, 3.0) * step(0.45, hash(lane * 3.1 + floor(cell.y) + grain));
		float size = sin(PI * clamp(progress, 0.0, 1.0)) * (1.0 - lane * 0.2);
		inside = (0.3 * size - own.x - own.y * 0.75) * 0.11 * shown - 0.004;
	} else if (form == 8) {
		// Strokes that run towards the middle, before a great blow.
		inside = strokes(at, 40.0, 0.35, 0.2 + 0.5 * progress, drawn) - 0.02 * step(0.9, progress);
	}
	inside = min(inside, (free - 0.5) * 0.1);
	float soft = max(fwidth(at.y), 0.0005) * 1.2;
	vec3 body = mix(base.rgb, core.rgb, smoothstep(-soft, soft, inside - INK - hot * (0.3 + progress)));
	if (form == 6) {
		body = blade > 0.0 ? base.rgb : dark.rgb;
	}
	vec4 paint = vec4(mix(dark.rgb, body, smoothstep(-soft, soft, inside - INK * 0.5)), smoothstep(-soft, soft, inside) * strength);

	if (low > 0.0) {
		// Two beats like a heart, close together; the teeth grow with them.
		float pulse = exp(-beat * 7.0) + 0.7 * exp(-fract(beat + 0.78) * 7.0);
		float depth = (0.13 + 0.12 * pulse) * low * free + 0.001;
		float torn = teeth(from_side, at.y + 0.17 * sign(at.x), 0.42, depth * 1.6, 5.0 + sign(at.x));
		torn = max(torn, teeth(from_side, at.y, 0.17, depth * 0.7, 9.0 - sign(at.x)));
		float shown = smoothstep(-soft, soft, torn) * 0.9;
		vec3 red = mix(low_dark.rgb, low_color.rgb, smoothstep(-soft, soft, torn - INK * 0.6));
		paint = vec4(mix(red, paint.rgb, paint.a), max(shown, paint.a));
	}
	COLOR = paint;
}
