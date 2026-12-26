shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_opaque;
// A painted flame on one card that stands upright and turns to the camera: a wide dark tongue, a
// lighter one, and a pale heart, licking upwards. The card's origin is the foot of the fire.

uniform vec3 edge_color : source_color = vec3(0.98, 0.30, 0.10);
uniform vec3 body_color : source_color = vec3(1.0, 0.60, 0.16);
uniform vec3 heart_color : source_color = vec3(1.0, 0.93, 0.62);
uniform float brightness = 1.5;

varying float v_phase;

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float soft_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 at = fract(p);
	at = at * at * (3.0 - 2.0 * at);
	return mix(mix(hash(cell), hash(cell + vec2(1.0, 0.0)), at.x), mix(hash(cell + vec2(0.0, 1.0)), hash(cell + vec2(1.0, 1.0)), at.x), at.y);
}

void vertex() {
	vec3 foot = MODEL_MATRIX[3].xyz;
	vec3 to_eye = (MAIN_CAM_INV_VIEW_MATRIX[3].xyz - foot) * vec3(1.0, 0.0, 1.0);
	vec3 across = normalize(cross(vec3(0.0, 1.0, 0.0), to_eye + vec3(0.0001, 0.0, 0.0)));
	vec3 place = foot + across * VERTEX.x * length(MODEL_MATRIX[0].xyz) + vec3(0.0, VERTEX.y * length(MODEL_MATRIX[1].xyz), 0.0);
	VERTEX = (inverse(MODEL_MATRIX) * vec4(place, 1.0)).xyz;
	v_phase = hash(foot.xz) * 40.0;
}

void fragment() {
	float high = 1.0 - UV.y;
	float time = TIME * 1.7 + v_phase;
	float lick = soft_noise(vec2(UV.x * 3.4 + v_phase, high * 2.2 - time * 1.5)) - 0.5;
	float curl = soft_noise(vec2(UV.x * 7.0, high * 4.6 - time * 2.6)) - 0.5;
	float side = abs(UV.x - 0.5 + lick * 0.34 * high) * 2.0;
	// Round below, pointed above.
	float body = 0.72 * pow(max(1.0 - high, 0.0), 0.72) * smoothstep(-0.12, 0.2, high) + curl * 0.3 * high;
	float inside = body - side;
	if (inside < 0.0) {
		discard;
	}
	ALBEDO = mix(edge_color, body_color, step(0.13, inside));
	ALBEDO = mix(ALBEDO, heart_color, step(0.34, inside + (0.25 - high) * 0.3)) * brightness;
}
