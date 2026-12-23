shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_opaque;
// Falling water in flat anime tones. UV is in metres across and down the
// sheet; UV2 runs from 0 to 1 across it and from the lip to the foot.

uniform vec3 shade_color : source_color = vec3(0.36, 0.72, 0.90);
uniform vec3 water_color : source_color = vec3(0.68, 0.90, 0.97);
uniform vec3 foam_color : source_color = vec3(0.98, 1.0, 1.0);
uniform float fall_speed = 8.0;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash12(cell), hash12(cell + vec2(1.0, 0.0)), f.x),
		mix(hash12(cell + vec2(0.0, 1.0)), hash12(cell + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	float fall = UV.y - TIME * fall_speed;
	float streaks = value_noise(vec2(UV.x * 1.6, fall * 0.16)) * 0.65
		+ value_noise(vec2(UV.x * 4.5 + 11.0, fall * 0.3)) * 0.35;
	vec3 color = mix(shade_color, water_color, smoothstep(0.34, 0.40, streaks));
	float foam = smoothstep(0.58, 0.63, streaks + smoothstep(0.7, 1.0, UV2.y) * 0.25);
	foam = max(foam, 1.0 - smoothstep(0.02, 0.05, UV2.y));
	color = mix(color, foam_color, foam);

	float side = abs(UV2.x * 2.0 - 1.0);
	float ragged = value_noise(vec2(UV2.x * 9.0, fall * 0.35)) * 0.22;
	ALBEDO = color;
	ALPHA = step(side, 1.0 - ragged);
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
