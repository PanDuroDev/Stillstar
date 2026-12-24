shader_type spatial;
// The ink line of Birds: an inverted hull that moves with the paint.
render_mode unshaded, cull_front, shadows_disabled;

#define BIRD
#include "wildlife.gdshaderinc"

uniform vec3 outline_color : source_color = vec3(0.24, 0.15, 0.17);
uniform float width_per_metre = 0.0009;
/// Set back along the view, so that a crease in the feathers does not show it as a dark chip.
uniform float set_back = 0.01;

void vertex() {
	move_bird(VERTEX, NORMAL, UV2, INSTANCE_CUSTOM);
	VERTEX = thicken(VERTEX, NORMAL, MODELVIEW_MATRIX, width_per_metre);
	vec3 seen = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	POSITION = PROJECTION_MATRIX * vec4(seen + normalize(seen) * set_back, 1.0);
}

void fragment() {
	ALBEDO = outline_color;
}
