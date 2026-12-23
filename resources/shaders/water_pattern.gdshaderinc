// Drifting cells shared by the water surface and the light it throws on the bed.

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

// Distance to the border between wobbling cells.
float cell_border(vec2 p, float time) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	float nearest = 8.0;
	float second = 8.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 offset = vec2(float(x), float(y));
			vec2 point = 0.5 + 0.42 * sin(time * 0.7 + 6.2831 * hash22(cell + offset));
			float d = length(offset + point - f);
			if (d < nearest) {
				second = nearest;
				nearest = d;
			} else {
				second = min(second, d);
			}
		}
	}
	return second - nearest;
}

// Bright net of light on the bed.
float caustics(vec3 bed, float time) {
	vec2 p = bed.xz * 0.45 + bed.y * 0.12;
	p += vec2(sin(p.y * 1.3 + time * 0.6), cos(p.x * 1.1 - time * 0.5)) * 0.3;
	return 1.0 - smoothstep(0.0, 0.16, cell_border(p, time * 1.4));
}
