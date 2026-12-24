shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;
// Little crowns where drops strike the ground near the camera. See rainfall.gd. On water the
// water shader draws rings instead.

global uniform vec4 sky_tint;

uniform sampler2D cover_map : filter_linear, repeat_enable;
uniform float cover_reach = 48.0;
uniform float amount = 0.0;

const float REACH = 26.0;
const float BEAT = 0.38;

varying float v_age;

vec2 hash22(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.xx + q.yz) * q.zy);
}

void vertex() {
	float time = TIME / BEAT + UV2.y * 5.0;
	v_age = fract(time);
	// Each splash is somewhere else in the world at every beat.
	vec2 spot = hash22(vec2(floor(time), VERTEX.x * 997.0)) * REACH;
	vec2 corner = CAMERA_POSITION_WORLD.xz - REACH * 0.5;
	spot = corner + mod(spot - corner, REACH);
	vec2 cover = textureLod(cover_map, spot / cover_reach, 0.0).rg;
	vec3 place = vec3(spot.x, cover.r + 0.01, spot.y);
	vec3 to_eye = CAMERA_POSITION_WORLD - place;
	vec3 right = normalize(vec3(to_eye.z, 0.0, -to_eye.x));
	float size = mix(0.10, 0.2, fract(UV2.y * 3.7)) * (0.5 + 0.5 * v_age);
	bool is_shown = UV2.x < amount && cover.g < 0.1 && cover.r > -9000.0;
	VERTEX = is_shown ? place + right * (UV.x - 0.5) * size * 1.7 + vec3(0.0, UV.y * size, 0.0) : CAMERA_POSITION_WORLD;
}

void fragment() {
	vec2 p = vec2(UV.x * 2.0 - 1.0, UV.y);
	// Three drops leap out on short arcs from a flat rim.
	float shape = 0.0;
	for (int drop = -1; drop <= 1; drop++) {
		vec2 at = vec2(float(drop) * v_age * 0.8, (0.25 + 2.6 * v_age * (1.0 - v_age)) * (drop == 0 ? 1.0 : 0.72));
		shape = max(shape, 1.0 - smoothstep(0.06, 0.13, length(p - at)));
	}
	float rim = 1.0 - smoothstep(0.03, 0.09, abs(length(p * vec2(1.0, 3.5)) - v_age * 0.9));
	ALBEDO = sky_tint.rgb;
	ALPHA = max(shape, rim * 0.7) * (1.0 - v_age * v_age) * 0.6;
}
