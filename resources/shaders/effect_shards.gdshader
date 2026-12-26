shader_type spatial;
// A burst of solid splinters, tiles, or drops in flat colours. They are opaque, so they cost
// little and always stand rightly before and behind each other.
render_mode unshaded, cull_disabled, shadows_disabled;

#include "effect_tones.gdshaderinc"
#include "effect_flight.gdshaderinc"

// form.x is the size of a piece, form.y the share of the pieces shown, form.z the ground's
// height from the middle, and form.w 1 for pieces that tumble instead of pointing ahead.

varying flat float v_shade;

void vertex() {
	float id = UV2.x;
	vec3 chances = flight_chances(id);
	float own_life = mix(0.55, 1.0, chances.z);
	float life = play.x / own_life;
	float time = play.x * flight_pace.w;
	float force = mix(0.35, 1.0, fract(chances.z * 7.3));
	vec3 way = flight_direction(chances);
	vec3 place = flight_place(way, force, time);
	vec3 speed = flight_speed(way, force, time);
	vec3 up = normalize(speed + vec3(0.0, 0.0001, 0.0));
	if (form.w > 0.5) {
		float spin = (chances.x - 0.5) * 18.0 * time + chances.y * TAU;
		up = vec3(cos(spin), sin(spin), sin(spin * 0.7 + chances.z * 6.0) * 0.6);
		up = normalize(up);
	}
	vec3 side = normalize(cross(up, vec3(chances.y - 0.5, 0.3, chances.x - 0.5)));
	vec3 deep = cross(side, up);
	float size = form.x * mix(0.55, 1.25, chances.x) * smoothstep(1.0, 0.55, life) * step(id, form.y);
	place.y = max(place.y, form.z + form.x * 0.02);
	VERTEX = place + (side * VERTEX.x + up * VERTEX.y + deep * VERTEX.z) * size;
	NORMAL = side * NORMAL.x + up * NORMAL.y + deep * NORMAL.z;
	v_shade = fract(id * 37.7 + play.y);
}

void fragment() {
	vec3 paint = v_shade < 0.3 ? tone_core.rgb : v_shade < 0.72 ? tone_base.rgb : tone_edge.rgb;
	// One side of a piece lies in its own shade, and ink runs along its edges.
	paint = mix(paint, tone_dark.rgb, 0.45 * step(NORMAL.y, -0.05));
	ALBEDO = effect_inked(paint, UV);
}
