shader_type sky;
render_mode use_half_res_pass;
// Bright anime-style sky with drifting, crisp two-tone cumulus clouds. The clouds are marched
// through a thin slab in the half-resolution pass; the radiance map only gets
// the gradient and a cheap cloud tint so ambient light stays stable. SkyLight sets the colours
// for the hour and the weather, and places the sun, the moon, and the stars.

uniform vec4 zenith_color : source_color = vec4(0.13, 0.42, 0.86, 1.0);
uniform vec4 horizon_color : source_color = vec4(0.66, 0.88, 0.98, 1.0);
uniform vec4 ground_color : source_color = vec4(0.50, 0.74, 0.86, 1.0);
uniform vec4 cloud_lit_color : source_color = vec4(1.0, 0.99, 0.96, 1.0);
uniform vec4 cloud_shadow_color : source_color = vec4(0.62, 0.74, 0.93, 1.0);
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.34;
uniform float cloud_density : hint_range(0.0, 4.0) = 3.0;
uniform float cloud_scale = 1.0;
uniform vec2 cloud_drift = vec2(0.012, 0.005);
// The warm part of the sky low around the sun; alpha is its strength.
uniform vec4 glow_color : source_color = vec4(1.0, 0.85, 0.6, 0.0);
uniform vec3 sun_direction = vec3(-0.35, 0.74, 0.57);
uniform vec3 moon_direction = vec3(0.0, 0.5, -0.87);
// Stars, the band of the galaxy, and the moon.
uniform float stars : hint_range(0.0, 1.0) = 0.0;
// 0 while the sun and the moon trade places, so that no cloud changes its lit side at once.
uniform float cloud_light : hint_range(0.0, 1.0) = 1.0;
// A closed layer of cloud before which no disc or star shows.
uniform float veil : hint_range(0.0, 1.0) = 0.0;
// Lightning: the clouds light up around the stroke, within a share of the sky's half turn.
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform vec3 flash_direction = vec3(0.0, 1.0, 0.0);
uniform float flash_spread = 0.3;
uniform vec4 flash_color : source_color = vec4(0.9, 0.93, 1.0, 1.0);
uniform int cloud_steps : hint_range(4, 32) = 24;

const float CLOUD_BOTTOM = 1.0;
const float CLOUD_THICKNESS = 0.55;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float value_noise(vec3 p) {
	vec3 cell = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash13(cell), hash13(cell + vec3(1, 0, 0)), f.x),
			mix(hash13(cell + vec3(0, 1, 0)), hash13(cell + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash13(cell + vec3(0, 0, 1)), hash13(cell + vec3(1, 0, 1)), f.x),
			mix(hash13(cell + vec3(0, 1, 1)), hash13(cell + vec3(1, 1, 1)), f.x), f.y),
		f.z);
}

float fbm(vec3 p, int octaves) {
	float total = 0.0;
	float amplitude = 0.5;
	for (int i = 0; i < octaves; i++) {
		total += value_noise(p) * amplitude;
		p = p * 2.03 + vec3(17.1, 9.2, 5.7);
		amplitude *= 0.5;
	}
	return total;
}

float cloud_at(vec3 p, int octaves) {
	float height = clamp((p.y - CLOUD_BOTTOM) / CLOUD_THICKNESS, 0.0, 1.0);
	vec3 q = p / cloud_scale + vec3(cloud_drift.x, 0.0, cloud_drift.y) * TIME;
	// Flat bases and rounded tops.
	float profile = smoothstep(0.0, 0.12, height) * (1.0 - height * height);
	float shape = fbm(q * 1.6, octaves) + profile * 0.2 - 0.2;
	return smoothstep(0.0, 0.1, shape - (1.0 - cloud_coverage) * 0.72) * profile;
}

// The closed grey layer has no billows of its own, and an even light in it would look like a
// second sun. So the light comes through in heaps.
float lightning(vec3 dir) {
	if (flash < 0.005) {
		return 0.0;
	}
	float near = flash * (0.1 + 0.9 * exp((dot(dir, flash_direction) - 1.0) / flash_spread));
	vec3 place = dir / (abs(dir.y) + 0.25) * 4.0 + vec3(cloud_drift.x, 0.0, cloud_drift.y) * TIME;
	return near * mix(0.12, 1.0, smoothstep(0.36, 0.6, fbm(place, 4)));
}

vec3 sky_gradient(vec3 dir) {
	float up = max(dir.y, 0.0);
	vec3 color = mix(horizon_color.rgb, zenith_color.rgb, 1.0 - exp(-up * 3.2));
	// The glow spreads along the horizon towards the sun.
	float toward = dot(normalize(dir.xz + 1e-5), normalize(sun_direction.xz + 1e-5)) * 0.5 + 0.5;
	float low = exp(-up * 4.5) * mix(0.15, 1.0, toward * toward);
	color = mix(color, glow_color.rgb, low * glow_color.a);
	return mix(color, ground_color.rgb, smoothstep(0.0, -0.12, dir.y));
}

vec4 march_clouds(vec3 dir, vec3 sun) {
	float start = CLOUD_BOTTOM / dir.y;
	float step_length = CLOUD_THICKNESS / dir.y / float(cloud_steps);
	float jitter = hash13(dir * 913.0) * 0.7;
	float transmittance = 1.0;
	vec3 color = vec3(0.0);
	float forward = pow(max(dot(dir, sun), 0.0), 12.0);
	float storm = lightning(dir);
	for (int i = 0; i < cloud_steps; i++) {
		vec3 p = dir * (start + (float(i) + jitter) * step_length);
		float density = cloud_at(p, 4);
		if (density > 0.01) {
			float toward_sun = cloud_at(p + sun * 0.10, 3) + cloud_at(p + sun * 0.24, 3);
			// Hard step between the lit and shaded sides, as if painted.
			float light = smoothstep(0.2, 0.5, exp(-toward_sun * 0.9));
			light = mix(0.45, light, cloud_light) + storm * 0.6;
			vec3 lit = mix(cloud_shadow_color.rgb, cloud_lit_color.rgb * (1.0 + forward * 0.5), light);
			// Thin places let more of it through, which draws the billows.
			lit = mix(lit, flash_color.rgb, storm * mix(0.8, 0.55, clamp(density, 0.0, 1.0)));
			float absorbed = 1.0 - exp(-density * cloud_density * 0.42);
			color += lit * absorbed * transmittance;
			transmittance *= 1.0 - absorbed;
			if (transmittance < 0.03) {
				break;
			}
		}
	}
	float alpha = 1.0 - transmittance;
	// Distant clouds dissolve into the haze.
	float haze = smoothstep(0.02, 0.22, dir.y);
	return vec4(color / max(alpha, 0.001), alpha * haze);
}

// Stars in a grid of cells on the dome: a few bright ones, many faint, some of them blue or gold.
vec3 star_field(vec3 dir) {
	vec3 color = vec3(0.0);
	for (int layer = 0; layer < 2; layer++) {
		float size = layer == 0 ? 34.0 : 78.0;
		vec3 cell = floor(dir * size);
		float chance = hash13(cell + float(layer) * 51.0);
		if (chance < 0.86) {
			continue;
		}
		vec3 spot = (cell + 0.3 + 0.4 * vec3(hash13(cell + 3.1), hash13(cell + 7.7), hash13(cell + 11.3))) / size;
		float away = length(dir - normalize(spot)) * size;
		float twinkle = 0.72 + 0.28 * sin(TIME * mix(1.0, 3.2, fract(chance * 97.0)) + chance * 500.0);
		float bright = mix(0.25, 1.0, pow(fract(chance * 31.0), 3.0)) * (layer == 0 ? 1.3 : 0.7);
		float core = 1.0 - smoothstep(0.03, 0.12, away);
		// Its cell clips a star that lies off the dome's shell.
		color += mix(vec3(0.7, 0.85, 1.0), vec3(1.0, 0.88, 0.66), fract(chance * 13.0)) * core * bright * twinkle;
	}
	float band = 1.0 - smoothstep(0.0, 0.42, abs(dot(dir, normalize(vec3(0.55, 0.35, 0.76))) + 0.1));
	float dust = fbm(dir * 5.0 + 3.0, 3);
	color += mix(vec3(0.10, 0.16, 0.42), vec3(0.34, 0.24, 0.52), dust) * band * smoothstep(0.32, 0.75, dust) * 0.55;
	return color;
}

// A great painted moon: cool seas on a pale disc, in a wide halo.
vec4 moon(vec3 dir) {
	float facing = dot(dir, moon_direction);
	float halo = pow(max(facing, 0.0), 40.0) * 0.22 + pow(max(facing, 0.0), 900.0) * 0.35;
	vec3 right = normalize(cross(moon_direction, vec3(0.0, 1.0, 0.0)));
	vec2 p = vec2(dot(dir, right), dot(dir, cross(right, moon_direction))) / 0.042;
	float disc = (1.0 - smoothstep(0.96, 1.02, length(p))) * step(0.0, facing);
	float seas = smoothstep(0.42, 0.5, fbm(vec3(p * 1.5 + 4.0, 1.0), 3));
	vec3 face = mix(vec3(1.0, 0.98, 0.90), vec3(0.72, 0.80, 0.95), seas * 0.6);
	return vec4(mix(vec3(0.45, 0.62, 1.0) * halo, face * 1.15, disc), disc);
}

void sky() {
	vec3 sun = LIGHT0_ENABLED ? LIGHT0_DIRECTION : vec3(0.0, 1.0, 0.0);
	vec3 color = sky_gradient(EYEDIR);
	if (AT_CUBEMAP_PASS) {
		COLOR = mix(color, cloud_lit_color.rgb * 0.8, smoothstep(0.05, 0.4, EYEDIR.y) * cloud_coverage * 0.4);
	} else if (AT_HALF_RES_PASS) {
		vec4 clouds = EYEDIR.y > 0.02 ? march_clouds(EYEDIR, sun) : vec4(0.0);
		COLOR = clouds.rgb;
		ALPHA = clouds.a;
	} else {
		float clear = 1.0 - veil;
		if (stars > 0.01 && clear > 0.01 && EYEDIR.y > -0.02) {
			float above = smoothstep(0.0, 0.3, EYEDIR.y) * stars * clear;
			vec4 disc = moon(EYEDIR);
			color += star_field(EYEDIR) * above * (1.0 - disc.a);
			color = mix(color, vec3(0.0), disc.a * above) + disc.rgb * above;
		}
		float facing = max(dot(EYEDIR, sun_direction), 0.0) * step(-0.12, sun_direction.y);
		clear *= smoothstep(-0.03, 0.02, EYEDIR.y);
		color += vec3(1.0, 0.85, 0.6) * (pow(facing, 24.0) * 0.18 + pow(facing, 350.0) * 0.6) * clear;
		color += vec3(1.0, 0.95, 0.85) * smoothstep(0.99985, 0.99995, facing) * 12.0 * clear;
		color = mix(color, flash_color.rgb, lightning(EYEDIR) * 0.4);
		COLOR = mix(color, HALF_RES_COLOR.rgb, HALF_RES_COLOR.a);
	}
}
