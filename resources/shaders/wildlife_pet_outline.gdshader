shader_type spatial;
// The ink line of Pets: an inverted hull, set back a little along the view. Where the skin
// folds at a hip or shoulder the hull would otherwise show through as a dark slit.
render_mode unshaded, cull_front, shadows_disabled;

uniform vec3 outline_color : source_color = vec3(0.24, 0.15, 0.17);
uniform float width_per_metre = 0.0011;
uniform float set_back = 0.035;

void vertex() {
	float view_distance = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	VERTEX += NORMAL * clamp(view_distance * width_per_metre, 0.0008, 0.008);
	vec3 seen = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	POSITION = PROJECTION_MATRIX * vec4(seen + normalize(seen) * set_back, 1.0);
}

void fragment() {
	ALBEDO = outline_color;
}
