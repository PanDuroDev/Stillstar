shader_type spatial;
// Drawn over a struck stone: dark cracks with a pale lip that spread around every blow.
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled;

/// Where the blows landed, in world space, and how far the cracks reach in w.
uniform vec4 marks[6];
uniform int mark_count = 0;
/// 0 whole, 1 about to break; worn stones crack wider.
uniform float wear : hint_range(0.0, 1.0) = 0.0;
uniform float cell_size = 0.35;
uniform vec4 ink : source_color = vec4(0.09, 0.07, 0.12, 1.0);
uniform vec4 lip : source_color = vec4(1.0, 0.98, 0.92, 1.0);

varying vec3 place;

vec3 hash(vec3 p) {
	p = vec3(dot(p, vec3(127.1, 311.7, 74.7)), dot(p, vec3(269.5, 183.3, 246.1)), dot(p, vec3(113.5, 271.9, 124.6)));
	return fract(sin(p) * 43758.5453);
}

/// Distance to the nearest border between two cells: a crack runs along it.
float border(vec3 p) {
	vec3 cell = floor(p);
	vec3 at = p - cell;
	float near = 8.0;
	float next = 8.0;
	for (int x = -1; x <= 1; x++) {
		for (int y = -1; y <= 1; y++) {
			for (int z = -1; z <= 1; z++) {
				vec3 step_to = vec3(float(x), float(y), float(z));
				float away = length(step_to + hash(cell + step_to) - at);
				if (away < near) {
					next = near;
					near = away;
				} else if (away < next) {
					next = away;
				}
			}
		}
	}
	return next - near;
}

void vertex() {
	place = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float strength = 0.0;
	float crater = 0.0;
	for (int index = 0; index < mark_count; index++) {
		float away = distance(place, marks[index].xyz) / marks[index].w;
		strength = max(strength, 1.0 - away);
		crater = max(crater, 1.0 - away * 5.0);
	}
	if (strength <= 0.0) {
		discard;
	}
	float line = border(place / cell_size);
	// A side that runs along a border would turn black all over: measure across the surface.
	float slope = fwidth(line) * cell_size / max(length(fwidth(place)), 0.00001);
	line /= clamp(slope, 0.12, 1.0);
	float width = (0.05 + 0.08 * wear) * smoothstep(0.0, 0.7, strength) + 0.07 * max(crater, 0.0);
	float soft = min(fwidth(line), 0.05) + 0.004;
	float dark = 1.0 - smoothstep(width - soft, width + soft, line);
	float pale = 1.0 - smoothstep(width * 1.7 - soft, width * 1.7 + soft, line);
	ALBEDO = mix(lip.rgb, ink.rgb, dark);
	ALPHA = max(dark, pale * 0.5) * smoothstep(0.0, 0.3, strength);
}
