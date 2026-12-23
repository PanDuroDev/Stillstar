shader_type sky;
render_mode use_half_res_pass;
// Bright anime-style sky with drifting, crisp two-tone cumulus clouds. The clouds are marched
// through a thin slab in the half-resolution pass; the radiance map only gets
// the gradient and a cheap cloud tint so ambient light stays stable.

uniform vec4 zenith_color : source_color = vec4(0.13, 0.42, 0.86, 1.0);
uniform vec4 horizon_color : source_color = vec4(0.66, 0.88, 0.98, 1.0);
uniform vec4 ground_color : source_color = vec4(0.42, 0.56, 0.40, 1.0);
uniform vec4 cloud_lit_color : source_color = vec4(1.0, 0.99, 0.96, 1.0);
uniform vec4 cloud_shadow_color : source_color = vec4(0.62, 0.74, 0.93, 1.0);
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.34;
uniform float cloud_density : hint_range(0.0, 4.0) = 3.0;
uniform float cloud_scale = 1.0;
uniform vec2 cloud_drift = vec2(0.012, 0.005);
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

vec3 sky_gradient(vec3 dir) {
	float up = max(dir.y, 0.0);
	vec3 color = mix(horizon_color.rgb, zenith_color.rgb, 1.0 - exp(-up * 3.2));
	return mix(color, ground_color.rgb, smoothstep(0.0, -0.12, dir.y));
}

vec4 march_clouds(vec3 dir, vec3 sun) {
	float start = CLOUD_BOTTOM / dir.y;
	float step_length = CLOUD_THICKNESS / dir.y / float(cloud_steps);
	float jitter = hash13(dir * 913.0) * 0.7;
	float transmittance = 1.0;
	vec3 color = vec3(0.0);
	float forward = pow(max(dot(dir, sun), 0.0), 12.0);
	for (int i = 0; i < cloud_steps; i++) {
		vec3 p = dir * (start + (float(i) + jitter) * step_length);
		float density = cloud_at(p, 4);
		if (density > 0.01) {
			float toward_sun = cloud_at(p + sun * 0.10, 3) + cloud_at(p + sun * 0.24, 3);
			// Hard step between the lit and shaded sides, as if painted.
			float light = smoothstep(0.2, 0.5, exp(-toward_sun * 0.9));
			vec3 lit = mix(cloud_shadow_color.rgb, cloud_lit_color.rgb * (1.0 + forward * 0.5), light);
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
		float facing = max(dot(EYEDIR, sun), 0.0);
		color += vec3(1.0, 0.85, 0.6) * (pow(facing, 24.0) * 0.18 + pow(facing, 350.0) * 0.6);
		color += vec3(1.0, 0.95, 0.85) * smoothstep(0.99985, 0.99995, facing) * 12.0;
		COLOR = mix(color, HALF_RES_COLOR.rgb, HALF_RES_COLOR.a);
	}
}
