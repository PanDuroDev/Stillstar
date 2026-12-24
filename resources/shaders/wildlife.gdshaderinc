// The motion of birds and fish, shared by their paint and their outline. Models come from
// tools/build_animals.py: forward is -Z, UV2.x is the place along a wing or a side fin,
// and -1 on the legs; UV2.y is the share of the head's movement.

mat3 turn_x(float angle) {
	float c = cos(angle), s = sin(angle);
	return mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, c, s), vec3(0.0, -s, c));
}

mat3 turn_y(float angle) {
	float c = cos(angle), s = sin(angle);
	return mat3(vec3(c, 0.0, -s), vec3(0.0, 1.0, 0.0), vec3(s, 0.0, c));
}

mat3 turn_z(float angle) {
	float c = cos(angle), s = sin(angle);
	return mat3(vec3(c, s, 0.0), vec3(-s, c, 0.0), vec3(0.0, 0.0, 1.0));
}

mat3 turn_about(vec3 axis, float angle) {
	float c = cos(angle), s = sin(angle), k = 1.0 - c;
	return mat3(
		vec3(axis.x * axis.x * k + c, axis.x * axis.y * k + axis.z * s, axis.x * axis.z * k - axis.y * s),
		vec3(axis.x * axis.y * k - axis.z * s, axis.y * axis.y * k + c, axis.y * axis.z * k + axis.x * s),
		vec3(axis.x * axis.z * k + axis.y * s, axis.y * axis.z * k - axis.x * s, axis.z * axis.z * k + c)
	);
}

#ifdef BIRD
uniform vec3 shoulder;
uniform vec3 neck;
uniform vec3 hip;
/// Nose-up lean while standing; the head and legs undo it.
uniform float stand_lean = 0.45;
/// Swimmers keep their legs out of sight.
uniform bool hides_legs = false;
/// The round body that a folded wing lies on.
uniform vec3 flank_center;
uniform vec3 flank_radii = vec3(0.05);
/// A long wing folds up shorter, and lower than where it is spread.
uniform float folded_span = 0.8;
uniform float folded_drop = 0.012;

// pose: wing lift in radians, fold 0 to 1 and on to 2 as a standing bird bows, nod of the head in radians, turn of the head in radians.
void move_bird(inout vec3 vertex, inout vec3 normal, vec2 part, vec4 pose) {
	float fold = min(pose.y, 1.0);
	float lean = stand_lean * fold - max(pose.y - 1.0, 0.0);
	if (part.x < -0.5) {
		// Standing legs hang straight down; in flight they are drawn up into the feathers.
		mat3 leg = turn_x(-lean);
		vec3 root = hip * vec3(sign(vertex.x), 1.0, 1.0);
		float out_by = hides_legs ? 0.0 : smoothstep(0.1, 0.8, fold);
		vertex = root + leg * (vertex - root) * out_by;
		// A shorter normal gives a thinner line, so none is left of a leg that is drawn up.
		normal = leg * normal * max(out_by, 0.001);
	} else if (part.x > 0.0005) {
		float side = sign(vertex.x);
		vec3 root = shoulder * vec3(side, 1.0, 1.0);
		vec3 from = (vertex - root) * vec3(side, 1.0, 1.0);
		vec3 along = normal * vec3(side, 1.0, 1.0);
		// The outer wing follows the inner one late, so the beat runs out to the tips.
		mat3 beat = turn_z(pose.x * (0.62 + 0.55 * part.x) * (1.0 - fold));
		// Out, up, back becomes back, out, and down along the flank.
		mat3 tuck = turn_about(vec3(0.57735), -fold * 2.0944);
		from.x *= mix(1.0, folded_span, fold);
		// Shut feathers slide over each other, so the trailing edge narrows and smooths out.
		from.z *= mix(1.0, from.z > 0.0 ? 0.52 : 0.85, fold);
		from = tuck * (beat * from);
		along = tuck * (beat * along);
		// The folded wing lies on the flank and follows its curve.
		vec3 place = shoulder + from - vec3(0.0, folded_drop * fold, 0.0);
		vec3 round = (place - flank_center) / flank_radii;
		float width = sqrt(max(1.0 - round.y * round.y - round.z * round.z, 0.05));
		place.x = mix(place.x, flank_center.x + flank_radii.x * width + from.x * 0.6 + flank_radii.x * mix(0.16, 0.08, part.x), fold);
		vec3 outward = normalize(vec3(width / flank_radii.x, round.yz / flank_radii.yz));
		along = normalize(mix(along, outward * sign(along.x + 0.0001), fold * 0.75));
		from = place - shoulder;
		vertex = root + from * vec3(side, 1.0, 1.0);
		normal = along * vec3(side, 1.0, 1.0);
	} else if (part.y > 0.0) {
		mat3 look = turn_y(pose.w * part.y) * turn_x((-max(lean, 0.0) * 0.85 - pose.z) * part.y);
		vertex = neck + look * (vertex - neck);
		normal = look * normal;
	}
}
#endif

#ifdef FISH
/// From nose to tail, in metres.
uniform float body_length = 0.7;
uniform float swing = 0.09;

// pose: phase of the beat, its strength, the bend of a turn, and the spread of the side fins.
void move_fish(inout vec3 vertex, inout vec3 normal, vec2 part, vec4 pose) {
	float back = clamp(vertex.z / body_length + 0.45, 0.0, 1.05);
	if (part.x > 0.0) {
		float side = sign(vertex.x);
		float paddle = (sin(pose.x * 0.5 + side * 0.6) * 0.35 + pose.w) * part.x;
		vertex.y += paddle * part.x * body_length * 0.09;
	}
	// The wave grows towards the tail, as real fish swim, and the nose answers a little.
	float reach = mix(0.12, 1.0, smoothstep(0.15, 1.0, back)) * back + 0.05;
	float wave = pose.x - back * 4.2;
	float aside = sin(wave) * swing * body_length * reach * pose.y * 1.5 + pose.z * back * back * body_length * 0.3;
	float slope = -cos(wave) * 4.2 * swing * reach * pose.y * 1.5 + pose.z * back * 0.6;
	vertex.x += aside;
	normal = normalize(turn_y(slope) * normal);
}
#endif

vec3 thicken(vec3 vertex, vec3 normal, mat4 modelview, float width) {
	float away = length((modelview * vec4(vertex, 1.0)).xyz);
	return vertex + normal * clamp(away * width, 0.0006, 0.007);
}
