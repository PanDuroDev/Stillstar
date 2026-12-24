shader_type spatial;
// Inverted hull, about one pixel wide at gameplay distance.
render_mode unshaded, cull_front, shadows_disabled;

uniform vec3 outline_color : source_color = vec3(0.12, 0.06, 0.07);
uniform float width_per_metre = 0.0011;
/// The mesh keeps a rounded normal in its tangent, so the hull stays closed at hard edges.
uniform bool hull_from_tangent = false;

void vertex() {
	float view_distance = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	VERTEX += (hull_from_tangent ? TANGENT : NORMAL) * clamp(view_distance * width_per_metre, 0.0008, 0.008);
}

void fragment() {
	ALBEDO = outline_color;
}
