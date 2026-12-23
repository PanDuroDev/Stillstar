// Falling water in flat anime tones, shared by rivers and the columns behind them.
// Positions are in metres across and down the water, so both layers line up.

uniform vec3 fall_shade_color : source_color = vec3(0.26, 0.62, 0.86);
uniform vec3 fall_water_color : source_color = vec3(0.60, 0.87, 0.96);
uniform vec3 fall_foam_color : source_color = vec3(0.93, 0.98, 1.0);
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

float fall_streaks(vec2 p, float time) {
	float fall = p.y - time * fall_speed;
	return value_noise(vec2(p.x * 1.6 + 40.0, fall * 0.16)) * 0.65
		+ value_noise(vec2(p.x * 4.5 + 91.0, fall * 0.3)) * 0.35;
}

vec3 fall_color(float tone) {
	vec3 color = mix(fall_shade_color, fall_water_color, smoothstep(0.44, 0.52, tone));
	return mix(color, fall_foam_color, smoothstep(0.66, 0.72, tone));
}
