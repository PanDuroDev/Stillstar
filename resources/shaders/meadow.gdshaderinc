// What grass and the ground under it share, so that the meadow is one surface: its colours, the
// large masses of light and shade on it, and the waves of wind that run over it. terrain.gdshader
// holds a copy, because Terrain3D does not resolve includes.

const vec3 MEADOW_DEEP = vec3(0.040, 0.190, 0.062);
const vec3 MEADOW_MIDDLE = vec3(0.150, 0.400, 0.075);
const vec3 MEADOW_TIP = vec3(0.400, 0.640, 0.130);
// The masses in shade, as a share of the light, and those that face the sun.
const vec3 MEADOW_SHADE = vec3(0.50, 0.66, 0.76);
const vec3 MEADOW_LIT = vec3(1.10, 1.06, 0.94);
const vec2 MEADOW_WIND = vec2(0.8, 0.6);

// Wide drifts of warm and cool green, -1 to 1.
float meadow_drift(vec2 p) {
	return sin(p.x * 0.043 + sin(p.y * 0.031) * 2.0) * sin(p.y * 0.051 + sin(p.x * 0.027) * 2.0) * 0.65
		+ sin(p.x * 0.19 + sin(p.y * 0.13) * 1.7) * sin(p.y * 0.17 + sin(p.x * 0.11) * 1.9) * 0.35;
}

// Colour from the shade between the roots, 0, to the tips, 1.
vec3 meadow_paint(vec2 place, float light) {
	vec3 paint = mix(mix(MEADOW_DEEP, MEADOW_MIDDLE, smoothstep(0.0, 0.5, light)), MEADOW_TIP, smoothstep(0.4, 1.0, light));
	float drift = meadow_drift(place);
	return paint * (vec3(1.0) + drift * vec3(0.24, 0.05, -0.12));
}

// Which way the tufts lean out of soft domes a few metres wide; x and z, up to about 1 long.
vec2 meadow_lean(vec2 p) {
	p += vec2(sin(p.y * 0.23 + 1.3), sin(p.x * 0.19)) * 2.4;
	vec2 a = vec2(p.x * 0.8 + p.y * 0.6, p.y * 0.8 - p.x * 0.6) * 0.42;
	vec2 b = vec2(p.x * 0.5 - p.y * 0.87, p.y * 0.5 + p.x * 0.87) * 1.05 + sin(a.yx) * 0.8;
	return vec2(cos(a.x) * sin(a.y), sin(a.x) * cos(a.y)) * 0.8 + vec2(cos(b.x) * sin(b.y), sin(b.x) * cos(b.y)) * 0.42;
}

// 0 on the side of a dome away from the light, 1 on the side towards it.
float meadow_mass(vec2 lean, vec3 to_light) {
	return smoothstep(-0.2, 0.06, dot(lean, normalize(to_light.xz + vec2(0.0001))) + 0.08);
}

// Long bright waves that travel with the wind, 0 to 1.
float meadow_gust(vec2 p, float time) {
	float along = dot(p, MEADOW_WIND);
	float across = dot(p, vec2(-MEADOW_WIND.y, MEADOW_WIND.x));
	float wave = sin(along * 0.15 - time * 1.25 + sin(across * 0.06 + time * 0.11) * 2.0);
	wave += 0.55 * sin(along * 0.37 - time * 2.3 + sin(across * 0.14 - 1.0) * 2.1);
	return smoothstep(0.45, 1.35, wave);
}
