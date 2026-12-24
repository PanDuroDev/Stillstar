shader_type spatial;
// Inverted hull for the cast: a dark line in the paint's own hue. The mesh keeps a rounded
// normal in its tangent, and the line's width in the vertex colour's blue.
render_mode unshaded, cull_front, shadows_disabled;

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 line_tint : source_color = vec3(0.32, 0.2, 0.3);
uniform float width_per_metre = 0.00095;

void vertex() {
	float view_distance = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	VERTEX += TANGENT * clamp(view_distance * width_per_metre, 0.0007, 0.008) * COLOR.b;
	if (COLOR.b < 0.01) {
		VERTEX = vec3(0.0 / 0.0);
	}
}

void fragment() {
	ALBEDO = texture(albedo_texture, UV).rgb * line_tint * 0.55 + vec3(0.006, 0.003, 0.008);
}
