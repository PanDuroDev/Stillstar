shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_opaque;
// A solid column of falling water in flat anime tones, inside a torn outer veil.
// UV is in metres around and down the column; UV2.y runs from 0 at the lip to 1 at
// the foot. COLOR.r is 0 on the core and 1 on the veil.

uniform vec3 shade_color : source_color = vec3(0.26, 0.62, 0.86);
uniform vec3 water_color : source_color = vec3(0.60, 0.87, 0.96);
uniform vec3 foam_color : source_color = vec3(0.93, 0.98, 1.0);
uniform float fall_speed = 8.0;

varying float v_side_light;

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

void vertex() {
	// Lumps of water travel down with the fall.
	float lump = value_noise(vec2(UV.x * 0.6 + COLOR.r * 17.0, UV.y * 0.22 - TIME * fall_speed * 0.22));
	VERTEX += NORMAL * (lump - 0.4) * (0.5 + COLOR.r * 0.7) * smoothstep(0.02, 0.25, UV2.y);
	v_side_light = dot(normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz), normalize(vec3(-0.4, 0.5, 0.6)));
}

void fragment() {
	float fall = UV.y - TIME * fall_speed;
	float layer = COLOR.r;
	float streaks = value_noise(vec2(UV.x * 1.6 + layer * 31.0, fall * 0.16)) * 0.65
		+ value_noise(vec2(UV.x * 4.5 + 11.0, fall * 0.3)) * 0.35;
	float lit = streaks + v_side_light * 0.14;
	vec3 color = mix(shade_color, water_color, smoothstep(0.44, 0.52, lit));
	float foam = smoothstep(0.66, 0.72, lit + smoothstep(0.8, 1.0, UV2.y) * 0.22);
	ALBEDO = mix(color, foam_color, max(foam, layer * 0.3));
	// The veil opens into strands and is densest where the water breaks up.
	ALPHA = mix(1.0, step(0.66 - 0.1 * UV2.y, streaks), step(0.5, layer));
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
