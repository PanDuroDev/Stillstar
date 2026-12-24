shader_type spatial;
// The great crescent of a strong blow. UV.x follows the cut, UV.y runs from its hollow (0)
// to its cutting rim (1). It is painted, not added, so its colours hold in daylight.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 color : source_color = vec4(0.72, 1.0, 0.1, 1.0);
uniform vec4 accent : source_color = vec4(0.45, 0.2, 1.0, 1.0);
/// How far the blade has come; the crescent exists only behind it.
uniform float head = 0.0;
uniform float fade : hint_range(0.0, 1.0) = 1.0;
uniform float seed = 0.0;
/// Metres the crescent spreads outwards while it fades.
uniform float spread = 0.5;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = smoothstep(0.0, 1.0, fract(p));
	return mix(
		mix(hash(cell), hash(cell + vec2(1.0, 0.0)), f.x),
		mix(hash(cell + vec2(0.0, 1.0)), hash(cell + vec2(1.0, 1.0)), f.x), f.y
	);
}

void vertex() {
	VERTEX += NORMAL * spread * (1.0 - fade * fade);
}

void fragment() {
	float x = clamp(UV.x, 0.0, 1.0);
	float hollow = 1.0 - pow(max(sin(PI * x), 0.0), 0.6) * 0.96;
	float shape = smoothstep(hollow, hollow + 0.1, UV.y) * smoothstep(1.0, 0.985, UV.y);
	shape *= smoothstep(head, head - 0.03, x);
	float streak = noise(vec2(x * 5.0 + seed, UV.y * 20.0 + seed)) * 0.65
		+ noise(vec2(x * 14.0 - seed, UV.y * 46.0)) * 0.35;
	float age = clamp(head - x, 0.0, 1.0);
	float wear = age * 0.42 + (1.0 - fade) * 1.15 + (1.0 - UV.y) * 0.55;
	float left = smoothstep(0.0, 0.1, streak + 0.42 - wear);
	float heat = smoothstep(0.9, 0.98, UV.y) + smoothstep(0.07, 0.0, age) * 0.7;
	vec3 paint = mix(accent.rgb, color.rgb, smoothstep(0.3, 0.72, UV.y + streak * 0.25 - 0.12));
	// A dark inner line separates the crescent from bright ground.
	paint = mix(accent.rgb * 0.45, paint, smoothstep(hollow + 0.02, hollow + 0.12, UV.y));
	ALBEDO = mix(paint, vec3(1.0), clamp(heat, 0.0, 1.0)) * 1.35;
	ALPHA = clamp(shape * left, 0.0, 1.0) * 0.95;
}
