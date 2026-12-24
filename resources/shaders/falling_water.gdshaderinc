// Falling water in flat anime tones, shared by rivers and the columns behind them.
// Positions are metres across the water and seconds since the lip, so both layers line up
// and streaks stretch as the water gathers speed.

uniform vec3 fall_shade_color : source_color = vec3(0.26, 0.62, 0.86);
uniform vec3 fall_water_color : source_color = vec3(0.60, 0.87, 0.96);
uniform vec3 fall_foam_color : source_color = vec3(0.93, 0.98, 1.0);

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

// Strands side by side, each with its own rhythm. A shared grid of noise cells would send
// visible rows down the fall, one after another.
float strands(float across, float seconds, float rate) {
	float cell = floor(across);
	float f = across - cell;
	f = f * f * (3.0 - 2.0 * f);
	vec2 value;
	for (int i = 0; i < 2; i++) {
		float strand = cell + float(i);
		float own = hash12(vec2(strand, 7.3));
		float p = seconds * rate * mix(0.75, 1.3, own) + own * 97.0;
		// Rounded ends instead of square ones.
		float aside = (across - strand) * 1.2;
		p -= aside * aside;
		float beat = floor(p);
		float g = p - beat;
		g = g * g * (3.0 - 2.0 * g);
		value[i] = mix(hash12(vec2(strand, beat)), hash12(vec2(strand, beat + 1.0)), g);
	}
	return mix(value.x, value.y, f);
}

float fall_streaks(float across, float seconds, float time) {
	float when = time - seconds;
	// Neighbouring strands lean on each other as they fall.
	across += sin(when * 1.7 + across * 0.5) * 0.12;
	return strands(across * 1.3 + 40.0, when, 1.5) * 0.45
		+ strands(across * 3.1 + 91.0, when, 2.3) * 0.33
		+ strands(across * 7.0 + 17.0, when, 3.4) * 0.22;
}

// Lumps of water that travel down with the fall.
float fall_lump(float across, float seconds, float time) {
	return strands(across * 0.55 + 11.0, time - seconds, 1.6);
}

// Falling water breaks up into foam just above the pool, in ragged tongues.
float fall_breakup(float above, float streaks) {
	return 1.0 - smoothstep(0.0, 0.35, above - 0.5 - streaks * 2.6);
}

vec3 fall_color(float tone) {
	vec3 color = mix(fall_shade_color, fall_water_color, smoothstep(0.44, 0.52, tone));
	return mix(color, fall_foam_color, smoothstep(0.66, 0.72, tone));
}
