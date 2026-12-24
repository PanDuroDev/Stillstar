// The flight of a handful of pieces as a formula of time, so that one mesh is a whole burst and
// nothing has to be simulated. UV2.x numbers the pieces from 0 to 1.

/// The way they fly, and how far they spread around it: 0 a line, 1 a half ball, 2 a ball.
instance uniform vec4 flight_way : instance_index(6) = vec4(0.0, 1.0, 0.0, 1.0);
/// Metres per second, slowing per second, fall in metres per second squared, and the lifetime.
instance uniform vec4 flight_pace : instance_index(7) = vec4(4.0, 5.0, 6.0, 0.4);

vec3 flight_chances(float id) {
	vec3 p = vec3(id * 127.1, id * 311.7, id * 74.7) + play.y * vec3(1.7, 9.2, 4.3);
	return fract(sin(p) * 43758.5453);
}

vec3 flight_direction(vec3 chances) {
	float turn = chances.x * TAU;
	float height = chances.y * 2.0 - 1.0;
	vec3 ball = vec3(vec2(cos(turn), sin(turn)) * sqrt(max(1.0 - height * height, 0.0)), height).xzy;
	vec3 way = normalize(flight_way.xyz + vec3(0.0, 0.0001, 0.0));
	if (flight_way.w <= 1.0 && dot(ball, way) < 0.0) {
		ball = -ball;
	}
	return normalize(mix(way, ball, min(flight_way.w, 1.0)) + way * 0.001);
}

// Metres from the middle after `time` seconds.
vec3 flight_place(vec3 way, float force, float time) {
	float drag = max(flight_pace.y, 0.01);
	return way * flight_pace.x * force * (1.0 - exp(-drag * time)) / drag - vec3(0.0, 0.5 * flight_pace.z * time * time, 0.0);
}

vec3 flight_speed(vec3 way, float force, float time) {
	return way * flight_pace.x * force * exp(-flight_pace.y * time) - vec3(0.0, flight_pace.z * time, 0.0);
}
